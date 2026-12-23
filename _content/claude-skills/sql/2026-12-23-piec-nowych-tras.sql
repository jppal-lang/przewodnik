-- JP 2026-12-23: „pomimo tego, że nie mam poprawek, rusz z 5 nowymi trasami, jedna po drugiej”.
-- W drodze są 3 szkice (Spello, Urbino, Perugia) → zapas 8 = 5 nowych miast z planu tras. drafts-ahead.mjs (co godzinę, :47)
-- dokłada je do kolejki; gemini-queue pisze je po kolei (jedna po drugiej), w tygodniowym limicie Antigravity (0 $).
INSERT INTO ops.app_settings (name, value, note) VALUES ('drafts_ahead', '8', 'JP 2026-12-23: 5 nowych tras mimo nieprzejrzanych szkiców')
ON CONFLICT (name) DO UPDATE SET value = EXCLUDED.value, note = EXCLUDED.note, updated_at = now();
