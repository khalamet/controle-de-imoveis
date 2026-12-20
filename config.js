// Configuração pública compartilhada do Supabase.
// A chave anon é própria para uso no navegador; as permissões devem ser
// controladas por autenticação e políticas RLS no projeto Supabase.
window.APP_SUPABASE_URL = "https://xkiswuhpgbifjshjmuvf.supabase.co";
window.APP_SUPABASE_KEY =
  "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InhraXN3dWhwZ2JpZmpzaGptdXZmIiwicm9sZSI6ImFub24iLCJpYXQiOjE3Nzg5ODk4OTksImV4cCI6MjA5NDU2NTg5OX0.MfDgb2Ie-iuHtaSHOvI1w_lL8B5yqlSujJL-PMKhKGg";

if (window.supabase && !window.APP_SUPABASE_CLIENT) {
  window.APP_SUPABASE_CLIENT = window.supabase.createClient(
    window.APP_SUPABASE_URL,
    window.APP_SUPABASE_KEY
  );
}