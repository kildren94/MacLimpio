# MacLimpio

App nativa para macOS (SwiftUI) que reúne en una sola ventana:

### Espacio
| Sección | Qué hace |
|---|---|
| **Resumen** | Espacio en disco, RAM y CPU, estado de cada módulo, atajos y botón de «Análisis completo». |
| **Limpieza** | Cachés, registros, temporales, datos de Xcode (DerivedData y soporte de dispositivos), adjuntos descargados de Mail, instaladores .ipsw de iPhone/iPad, cachés de npm/Gradle, descargas incompletas y Papelera. |
| **Mapa del disco** | Gráfico de anillos interactivo (tipo DaisyDisk) de tu carpeta personal, el disco completo o cualquier carpeta. Haz clic para entrar, clic en el centro para subir. |
| **Archivos grandes** | Lista los archivos más pesados, con filtros por tamaño (50 MB – 5 GB) y por tiempo sin usar (1 mes – 1 año). Las bibliotecas de Fotos o iMovie cuentan como un solo elemento. |
| **Duplicados** | Encuentra archivos idénticos comparando su contenido (SHA-256), aunque tengan otro nombre. Marca todo menos la copia más antigua y nunca deja borrar todas las copias de un archivo. |
| **Respaldos y snapshots** | Respaldos de iPhone/iPad guardados en el Mac (con fecha y tamaño) y snapshots locales de Time Machine, que se pueden eliminar. |
| **Residuos de apps** | Preferencias, cachés y contenedores de apps que ya desinstalaste. |

### Aplicaciones y rendimiento
| Sección | Qué hace |
|---|---|
| **Aplicaciones** | Tamaño y último uso de cada app; desinstalación completa o «restablecer». |
| **Inicio automático** | Activa o desactiva con un interruptor los agentes y servicios que arrancan solos, y quita ítems de inicio de sesión. Desactivar no borra nada. |
| **Procesos** | Apps agrupadas con sus procesos auxiliares (p. ej., Chrome + sus «Helper»), ordenadas por memoria o CPU, con botones para salir o forzar salida. Se actualiza cada 3 segundos. |
| **Mantenimiento** | Liberar RAM, vaciar caché DNS, reindexar Spotlight, scripts de mantenimiento de macOS, reparar «Abrir con», restablecer Vista rápida, reiniciar Dock/Finder y, si los tienes, limpiar simuladores de Xcode y Docker. |
| **Batería** | Salud (% de la capacidad original), condición, ciclos, temperatura, estado de carga y consejos. |
| **Barra de menú** | Ícono con el espacio libre; al hacer clic muestra disco, RAM, CPU, lo que más consume y una limpieza rápida. Se activa o desactiva en **MacLimpio › Preferencias** (⌘,). |

### Protección
| Sección | Qué hace |
|---|---|
| **Seguridad** | Revisa Gatekeeper, SIP, el firewall y XProtect; busca indicadores de malware y adware conocidos para Mac; analiza los LaunchAgents/LaunchDaemons (firma, carpetas ocultas, scripts que descargan código, nombres que imitan a Apple); verifica la firma de cada app; detecta ejecutables ocultos; revisa `/etc/hosts`, `crontab`, perfiles de configuración y extensiones de Chrome/Brave/Edge/Opera/Vivaldi. Opcionalmente compara archivos contra tu propia lista de hashes SHA-256. |

**Nada se borra sin confirmación.** Las apps, los residuos y los hallazgos de seguridad se mueven a la Papelera (recuperables). En Limpieza puedes elegir mover a la Papelera o borrar directamente.

## Instalación fácil (doble clic)

1. Descomprime `MacLimpio.zip` (doble clic sobre él).
2. Abre la carpeta `MacLimpio`, haz **clic derecho** sobre **«Instalar MacLimpio.command»** y elige **Abrir**. Si macOS avisa que es de un desarrollador no identificado, pulsa **Abrir** otra vez (solo pasa la primera vez).
3. Se abre una ventana de Terminal que hace todo sola:
   - Si faltan las herramientas de desarrollo de Apple, aparece una ventana de macOS: pulsa **Instalar**, espera a que termine y repite el paso 2.
   - Luego compila la app (3 a 5 minutos la primera vez), la copia a **Aplicaciones** y la abre.

Requisitos para usar la app: macOS 11 Big Sur o superior (Intel o Apple Silicon).

La forma más simple es descargar el `.dmg` ya compilado desde la página de Releases del repositorio en GitHub. Para compilarla tú mismo con el instalador de doble clic necesitas macOS 12 Monterey o superior, porque las herramientas de Apple para Big Sur traen una versión de Swift demasiado antigua. La app compilada sí funciona en Big Sur.

### Instalación manual (Terminal)

```bash
xcode-select --install   # solo la primera vez
cd MacLimpio
./build.sh --install     # compila, arma MacLimpio.app y la copia a /Applications
```

Sin `--install` la app queda en `build/MacLimpio.app`.

## Permisos que macOS te pedirá

- **Contraseña de administrador**: solo en tareas que tocan el sistema (eliminar snapshots, servicios del sistema, liberar RAM, DNS, Spotlight, scripts de mantenimiento). Es el diálogo normal de macOS; MacLimpio no ve ni guarda la contraseña.
- **Automatización › System Events**: la primera vez que abras «Inicio automático», para leer los ítems de inicio de sesión.

## Permiso recomendado: Acceso total al disco

macOS oculta varias carpetas (Papelera, contenedores de apps, Mail, etc.) a las apps que no tienen este permiso, y los análisis quedan incompletos.

1. Abre **Ajustes del Sistema › Seguridad y privacidad › Privacidad › Acceso total al disco** (en Big Sur y Monterey: *Preferencias del Sistema*).
2. Pulsa el candado, luego **+** y elige `MacLimpio.app`.
3. Cierra y vuelve a abrir MacLimpio.

La app muestra un aviso con un botón que abre ese panel directamente. Cada vez que recompilas, la firma cambia y puede que tengas que volver a darle el permiso.

## Firmas de malware propias

El módulo de Seguridad trae indicadores públicos de familias conocidas (Silver Sparrow, EvilQuest, KeRanger, Keydnap, FruitFly, Proton, OSX.Dok, Genieo, VSearch, Conduit, etc.). Puedes ampliarlo:

- **Firmas › Importar hashes de malware…**: elige cualquier `.txt`, `.csv` o `.json` con hashes SHA-256 (por ejemplo, una exportación de MalwareBazaar filtrada por macOS). La app extrae todos los hashes y los guarda.
- **Firmas › Abrir mi archivo de firmas**: abre `~/Library/Application Support/MacLimpio/firmas.json`, donde también puedes agregar rutas (`paths`) y etiquetas de LaunchAgents (`labels`) sospechosas:

```json
{
  "sha256": ["…64 caracteres hex…"],
  "paths": ["~/Library/Application Support/.algo_raro"],
  "labels": ["com.ejemplo.agente.malicioso"]
}
```

Con hashes cargados, el análisis revisa Descargas, Escritorio, `/Users/Shared`, `/tmp`, los programas de los LaunchAgents y el ejecutable principal de cada app.

## Limitaciones (importante)

- La sección de Seguridad es un **analizador por indicadores y heurísticas**, no un antivirus con motor en tiempo real. Complementa a XProtect (el antimalware integrado de macOS), no lo reemplaza. Si sospechas una infección seria, contrasta con Malwarebytes for Mac o KnockKnock/BlockBlock de Objective-See.
- Un hallazgo «Revisar» no significa malware: muchas herramientas legítimas (Homebrew, apps de código abierto) usan firmas ad-hoc o scripts.
- La detección de residuos usa los identificadores tipo `com.empresa.app`. Los marcados como «Revisar» pertenecen a un desarrollador del que todavía tienes otras apps: revísalos antes de borrarlos.
- Los elementos del sistema (`/Library/...`) piden tu contraseña al moverlos; los servicios del sistema se detienen del todo al reiniciar.
- Sin «Acceso total al disco», macOS pedirá permiso la primera vez que la app lea Escritorio, Documentos o Descargas. Con ese permiso no aparecen avisos.
- En macOS 14 Sonoma o posterior, sin «Acceso total al disco» la app no revisa los contenedores de otras apps (para evitar un aviso por cada app).
- Como la app no está firmada con una cuenta de desarrollador de Apple, cada versión nueva cuenta como otra app: después de actualizar puede que tengas que volver a darle «Acceso total al disco».
- En macOS 15 Sequoia o posterior, la primera vez que abras la app ve a **Ajustes del Sistema › Privacidad y seguridad** y pulsa **Abrir igualmente**.

### Protecciones incluidas

- Nada se borra sin confirmación, y lo que se borra va a la Papelera (salvo la propia Papelera y la Limpieza con la opción de Papelera desactivada).
- No se pueden borrar carpetas del sistema, tu carpeta personal, sus carpetas estándar ni las carpetas principales de la Biblioteca.
- No se pueden cerrar procesos internos de macOS ni desactivar componentes de inicio de Apple.
- Las tareas de mantenimiento irreversibles o que interrumpen tu trabajo piden confirmación.
- Los archivos que solo están en la nube (iCloud, Dropbox, OneDrive) nunca se descargan para analizarlos.
- Al borrar archivos se mueven a la Papelera: el espacio se libera al vaciarla.
- Los duplicados que son «clones» de APFS (copias hechas con el Finder en el mismo disco) comparten espacio, así que borrarlos puede liberar menos de lo indicado.
- El mapa del «Disco completo» omite carpetas que macOS protege incluso con Acceso total al disco, por lo que el total puede ser algo menor que el que muestra «Acerca de este Mac».

## Estructura del proyecto

```
Package.swift
build.sh
Support/            Info.plist e ícono
Sources/MacLimpio/
  App/              Punto de entrada, estado compartido, barra lateral y Preferencias
  Core/             Archivos, comandos, CPU/RAM, comandos de administrador y catálogo de apps
  Features/
    Dashboard/      Resumen
    Cleaner/        Limpieza
    DiskMap/        Mapa del disco (gráfico de anillos)
    LargeFiles/     Archivos grandes
    Duplicates/     Duplicados
    Backups/        Respaldos de iOS y snapshots de Time Machine
    Leftovers/      Residuos
    Apps/           Gestor y desinstalador
    Startup/        Inicio automático
    Processes/      Procesos
    Maintenance/    Mantenimiento
    Battery/        Batería
    MenuBar/        Ícono y panel de la barra de menú
    Security/       Motor de análisis, firmas y vista
  UI/               Componentes compartidos
```
