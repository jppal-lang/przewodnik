-- 2026-12-23: nowe miasta nie wchodziły do kolejki — ops.jobs.city_slug ma klucz obcy do ops.cities, a nowe miasto nie ma tam wiersza
-- („jobs_city_slug_fkey”). Panel „Nowa trasa” (admin_trip_enqueue) dopisuje teraz miasto ze statusem 'draft' (jak bin/trip-enqueue-lib.mjs).
CREATE OR REPLACE FUNCTION admin.admin_trip_enqueue(p_slug text, p_name text, p_country text, p_region text,
                                                    p_duration text, p_brief text, p_fresh boolean)
RETURNS json LANGUAGE plpgsql SECURITY DEFINER SET search_path = ops, pg_temp AS $f$
DECLARE v_slug text := lower(btrim(coalesce(p_slug, ''))); v_name text := btrim(coalesce(p_name, ''));
        v_country text := lower(btrim(coalesce(p_country, 'it'))); v_region text := lower(btrim(coalesce(p_region, '')));
        v_dur text := coalesce(nullif(btrim(p_duration), ''), 'half_day'); v_brief text := btrim(coalesce(p_brief, ''));
        v_rc text; v_req jsonb; v_id bigint; v_dup bigint;
BEGIN
  IF v_slug !~ '^[a-z0-9][a-z0-9-]{1,62}$' THEN RAISE EXCEPTION 'Slug: małe litery, cyfry i myślniki, 2–63 znaki (np. asyz).'; END IF;
  IF char_length(v_name) < 2 OR char_length(v_name) > 80 THEN RAISE EXCEPTION 'Nazwa miasta: od 2 do 80 znaków.'; END IF;
  IF v_name ~ '[\n\r"]' THEN RAISE EXCEPTION 'Nazwa bez cudzysłowów i nowych linii.'; END IF;
  IF v_country !~ '^[a-z]{2}$' THEN RAISE EXCEPTION 'Kraj: dwuliterowy kod (np. it).'; END IF;
  IF v_region !~ '^[a-z0-9][a-z0-9-]{1,62}$' THEN RAISE EXCEPTION 'Region: slug z public.regions (np. umbria, marche).'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.regions WHERE slug = v_region) THEN RAISE EXCEPTION 'Nieznany region „%” — nie ma go w public.regions.', v_region; END IF;
  SELECT country INTO v_rc FROM admin.regions WHERE slug = v_region;
  IF v_rc IS NOT NULL AND v_rc <> v_country THEN RAISE EXCEPTION 'Region „%” należy do kraju „%”, nie „%”.', v_region, v_rc, v_country; END IF;
  IF v_dur NOT IN ('half_day', 'full_day') THEN RAISE EXCEPTION 'Czas: half_day albo full_day.'; END IF;
  IF char_length(v_brief) > 2000 THEN RAISE EXCEPTION 'Życzenia do trasy: najwyżej 2000 znaków.'; END IF;

  PERFORM pg_advisory_xact_lock(hashtext('trip_enqueue:' || v_slug));
  SELECT id INTO v_dup FROM ops.jobs
   WHERE city_slug = v_slug AND kind = 'draft' AND worker = 'gemini' AND status IN ('queued', 'running') ORDER BY id LIMIT 1;
  IF v_dup IS NOT NULL THEN RAISE EXCEPTION 'Miasto „%” ma już zadanie #% w kolejce (queued/running) — nie dubluję.', v_slug, v_dup; END IF;

  v_req := jsonb_build_object('name', v_name, 'region', v_region, 'country', v_country, 'duration', v_dur);
  IF v_brief <> '' THEN v_req := v_req || jsonb_build_object('brief', v_brief); END IF;
  IF coalesce(p_fresh, false) THEN v_req := v_req || jsonb_build_object('fresh', true); END IF;

  -- nowe miasto: wiersz w tabeli miast z klucza obcego (klucz obcy ops.jobs.city_slug), status 'draft' nie publikuje niczego (2026-12-23)
  SELECT confrelid::regclass::text INTO v_rc FROM pg_constraint WHERE conname = 'jobs_city_slug_fkey' AND conrelid = 'ops.jobs'::regclass;
  IF v_rc IS NOT NULL THEN
    EXECUTE format('INSERT INTO %s (slug, region_slug, name, status) VALUES ($1, $2, $3, %L) ON CONFLICT (slug) DO NOTHING', v_rc, 'draft') USING v_slug, v_region, v_name;
  END IF;
  INSERT INTO ops.jobs (city_slug, kind, worker, status, request)
  VALUES (v_slug, 'draft', 'gemini', 'queued', v_req::text)
  RETURNING id INTO v_id;
  RETURN json_build_object('id', v_id, 'city_slug', v_slug, 'status', 'queued', 'request', v_req);
END $f$;
NOTIFY pgrst, 'reload schema';
