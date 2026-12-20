// Shared BikeMap database: SP, SJC and DC live together in the "bikemap-sp"
// Supabase project. The x-app-city header makes the database return only
// DC's map points, lanes and notifications. Realtime doesn't send headers,
// so live listeners check the row's `city` themselves.

const appCity = 'dc';

const supabaseUrl = 'https://dcxnctllnmhxferekyfg.supabase.co';

/// Publishable (anon) key — designed for client-side use.
const supabaseAnonKey =
    'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImRjeG5jdGxsbm1oeGZlcmVreWZnIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzkwNzc1MzUsImV4cCI6MjA5NDY1MzUzNX0.fH0tBfpus0QaZvPma7NnHEgWckEz-anTLBK6omxkDus';

const supabaseHeaders = {'x-app-city': appCity};

// Google sign-in client IDs (Google Cloud Console → APIs & Services →
// Credentials), the same as BikeMap SJC (same Supabase project). They are
// public identifiers, not secrets.
//   Web client: the one pasted into Supabase → Auth → Providers → Google.
//   Android also needs an "Android" OAuth client for package
//   com.bikemap.dc + the signing certificate's SHA-1 in that same
//   Google Cloud project, or the picker returns an error.
// While the web client is empty the "Continuar com Google" button is hidden.
const googleIosClientId = '';
const googleWebClientId =
    '167564548831-1impmoo4odo81nqf45f4ojjqf6slnf98.apps.googleusercontent.com';
