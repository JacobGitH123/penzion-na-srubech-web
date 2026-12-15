// Nastavení připojení k Supabase.
// Hodnoty najdeš v Supabase: Project Settings → API (Project URL a anon public key).
// Anon klíč je veřejný a smí být na webu – data chrání pravidla v databázi (RLS).
// Dokud tu nic není, web ukazuje lístek ze souboru data/menu.json.
window.PNS_CONFIG = {
  supabaseUrl: '',
  supabaseAnonKey: ''
};
