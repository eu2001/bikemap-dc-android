import 'localization.dart';
/// Termos de uso e regras da comunidade (App Store 1.2 / Google Play UGC).
///
/// Bump [currentTermsVersion] when the text changes in an important way:
/// every user is asked to accept the new version once (`accept_terms`).
const int currentTermsVersion = 1;

String get termsOfUseTitle => L('Terms of use and community rules', 'Términos de uso y reglas de la comunidad');

/// Full text. Lines that start with "N. " and the first line are headings
/// (rendered bold by TermsText).
String get termsOfUseText => L('''TERMS OF USE AND COMMUNITY RULES – BikeMap
Version 1 – December 2026

1. What BikeMap is
BikeMap is a collaborative map made by cyclists for cyclists. Places, alerts, photos, comments, group rides and other content are submitted by the users themselves. By using the app you agree to these terms.

2. Zero tolerance for offensive content and abuse
You may not post or send offensive, discriminatory or hateful content, harassment, threats, violence, nudity or sexual content, spam, advertising, deliberately false information, other people\'s personal data, or any illegal content. You also may not impersonate another person. There is zero tolerance for this kind of content or behavior: the content is removed and the account may be suspended or banned without prior notice.

3. Reporting and blocking
Every interaction between users can be reported: places, photos, comments, group rides, alerts and profiles. You can also block any user; after a block, you no longer see each other\'s content. Reports are reviewed by the BikeMap team within 24 hours, and content that violates these rules is removed and its author is warned, suspended or banned.

4. Map information
Map information is collaborative and may be wrong or outdated. Crash data comes from public sources (DC Open Data (Vision Zero)). Routes are suggestions: always obey signs and traffic laws, and use safety equipment. BikeMap is not responsible for accidents, losses or damages that occur during use.

5. Your account
You are responsible for what you post. Keep your sign-in details safe. You can delete your account at any time in Profile → Edit profile → Delete account; your personal data is erased and the places you created stay on the map anonymously.

6. Privacy
The use of your data follows the BikeMap Privacy Policy. Your rides and your location are only shared according to the privacy options you choose in the app.

7. Messages from the team
The BikeMap team may send you messages inside the app, for example to confirm information about a place. Users cannot send direct messages to each other.

8. Changes to these terms
These terms may be updated. When there are important changes, we will ask you to accept the new version.

Contact: bikemap.dc@gmail.com''', '''TÉRMINOS DE USO Y REGLAS DE LA COMUNIDAD – BikeMap
Versión 1 – diciembre de 2026

1. Qué es BikeMap
BikeMap es un mapa colaborativo hecho por ciclistas para ciclistas. Los lugares, avisos, fotos, comentarios, rodadas grupales y demás contenidos los envían los propios usuarios. Al usar la app aceptas estos términos.

2. Tolerancia cero con el contenido ofensivo y el abuso
No está permitido publicar ni enviar contenido ofensivo, discriminatorio o de odio, acoso, amenazas, violencia, desnudos o contenido sexual, spam, publicidad, información falsa a propósito, datos personales de otras personas ni ningún contenido ilegal. Tampoco está permitido hacerse pasar por otra persona. No hay tolerancia para este tipo de contenido o comportamiento: el contenido se elimina y la cuenta puede suspenderse o bloquearse sin previo aviso.

3. Denunciar y bloquear
Toda interacción entre usuarios puede denunciarse: lugares, fotos, comentarios, rodadas grupales, avisos y perfiles. También puedes bloquear a cualquier usuario; después del bloqueo dejan de ver el contenido del otro. El equipo de BikeMap revisa las denuncias en un plazo de 24 horas, y el contenido que infrinja estas reglas se elimina y su autor recibe una advertencia, o se le suspende o bloquea.

4. Información del mapa
La información del mapa es colaborativa y puede ser incorrecta o estar desactualizada. Los datos de accidentes provienen de fuentes públicas (DC Open Data (Vision Zero)). Las rutas son sugerencias: respeta siempre la señalización y las leyes de tránsito, y usa equipo de seguridad. BikeMap no se hace responsable de accidentes, pérdidas o daños ocurridos durante el uso.

5. Tu cuenta
Eres responsable de lo que publicas. Mantén tus datos de acceso seguros. Puedes eliminar tu cuenta en cualquier momento en Perfil → Editar perfil → Eliminar cuenta; tus datos personales se borran y los lugares que creaste quedan en el mapa de forma anónima.

6. Privacidad
El uso de tus datos sigue la Política de privacidad de BikeMap. Tus paseos y tu ubicación solo se comparten según las opciones de privacidad que elijas en la app.

7. Mensajes del equipo
El equipo de BikeMap puede enviarte mensajes dentro de la app, por ejemplo para confirmar información de un lugar. Los usuarios no pueden enviarse mensajes directos entre sí.

8. Cambios en estos términos
Estos términos pueden actualizarse. Cuando haya cambios importantes, te pediremos que aceptes la nueva versión.

Contacto: bikemap.dc@gmail.com''');
