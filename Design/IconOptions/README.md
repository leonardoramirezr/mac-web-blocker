# Propuestas de icono

Ocho conceptos para el icono de WebBlocker, dibujados como SVG de 1024 × 1024 sobre la retícula de iconos de macOS: cuerpo de 824 px con esquinas de superelipse (n = 5), luz cenital y sombra de 12 px.

![Las ocho propuestas](preview.png)

| # | Archivo | Concepto |
| --- | --- | --- |
| 01 | `01-escudo-esmaltado.svg` | El escudo actual como insignia de cromo y esmalte guilloché, con una señal de prohibido sobre un globo. |
| 02 | `02-boveda.svg` | Puerta de caja fuerte de acero torneado, con volante de cuatro radios y dial de combinación con un globo al centro. |
| 03 | `03-campana-de-cristal.svg` | Un globo de escritorio con red luminosa bajo una campana de vidrio, sobre terciopelo y una base de nogal con placa «INTERNET». |
| 04 | `04-alto.svg` | Señal de alto con un globo serigrafiado, tornillos con arandela y poste galvanizado frente al cielo. |
| 05 | `05-cortafuegos.svg` | Un muro de ladrillos levantándose delante de la ventana de un navegador con un sitio de video. |
| 06 | `06-candado-mundo.svg` | Candado de arco cromado cuyo cuerpo es el planeta, con cinturón de latón y brillo Aqua. |
| 07 | `07-reloj-de-arena.svg` | Reloj de arena de nogal y latón; al fondo, una esfera de reloj con la ventana de edición de 10:00 a 11:00 iluminada. |
| 08 | `08-barrera.svg` | Pluma de paso rojiblanca con baliza, cerrando una carretera que lleva a un sol con forma de globo. |

`generate_icons.py` (Python 3, sin dependencias) vuelve a generar los SVG:

```bash
python3 Design/IconOptions/generate_icons.py Design/IconOptions
```

Estos archivos son solo exploración: la app sigue usando `Resources/AppIcon.icns`, que genera `Scripts/generate-icon.swift`.
