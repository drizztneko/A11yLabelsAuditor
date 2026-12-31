# A11yLabelsAuditor

[English](README.md) · **Español**

Descubre qué [etiquetas de accesibilidad del App Store](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/overview-of-accessibility-nutrition-labels) (*Accessibility Nutrition Labels*) **no** está lista para declarar tu app de iOS.

A11yLabelsAuditor recorre las tareas habituales de tu app en un test de UI, audita cada pantalla en modo claro, en modo oscuro y con texto grande, y genera un informe HTML autocontenido, organizado por etiqueta del App Store. Empieza con un resumen de lo que conviene arreglar primero. Mira [un informe de ejemplo](docs/example-report.html) (descárgalo para abrirlo) y [el mismo informe para agentes de código](docs/example-report.md). Los informes están en inglés.

![Informe de ejemplo. Primero, un resumen con seis tipos de problema que arreglar. Después, una tarjeta por etiqueta del App Store con su resultado. Por último, capturas en modo claro, en modo oscuro y con texto grande, con cada problema recuadrado y numerado.](docs/report.gif)

> Las comprobaciones automáticas pueden encontrar problemas, pero no demostrar que una app cumple con una etiqueta. Por eso el informe nunca lo afirma: te indica qué debes comprobar a mano.

## Instalación

En Xcode, elige **File > Add Package Dependencies**, introduce esta URL y añade el producto `A11yLabelsAuditor` solo a tu **target de tests de UI**. Requiere iOS 17 y Xcode 16 o posterior.

```
https://github.com/drizztneko/A11yLabelsAuditor
```

Usa la regla **Up to Next Minor Version** desde la `0.2.0`. Antes de la 1.0, una versión menor puede cambiar la forma de usarla; las [notas de cada versión](https://github.com/drizztneko/A11yLabelsAuditor/releases) lo explican.

## Uso

Describe una tarea en un test de UI:

```swift
import A11yLabelsAuditor
import XCTest

final class AccessibilityLabelTests: XCTestCase {
    @MainActor
    func testLabels() throws {
        let audit = LabelAudit(name: "My App", claiming: [.voiceOver, .darkInterface])

        try audit.task("Add a habit") { step in
            try step.check("Habit list")
            step.app.buttons["add"].tap()
            try step.check("New habit")
        }

        try audit.finish(in: self)
    }
}
```

- Los pasos se ejecutan una vez por configuración, siempre con la app recién abierta.
- `claiming` son las etiquetas que declaras. El test **siempre falla si la auditoría contradice alguna**.
- No se tienen en cuenta el contraste de los emojis ni el contenido que queda detrás de una barra de pestañas flotante, porque la auditoría de Apple da resultados engañosos en esos casos. Para cubrir el contenido oculto, desplaza la pantalla y vuelve a llamar a `check`.
- Si tu app dibuja su propia barra flotante, indica sus botones y tampoco se tendrán en cuenta el contraste ni el texto cortado que queden detrás. El informe dice cuántos resultados se dejan fuera: `LabelAudit(app: app, name: "Mi app", floatingBar: [app.buttons["Inicio"], app.buttons["Ajustes"]])`.
- El resumen separa los fallos claros de los casi aprobados (*near misses*): contraste justo por debajo de lo que acepta la auditoría de Apple. Ambos hacen fallar el test.
- A veces la auditoría de Apple avisa de poco contraste donde hay suficiente, por ejemplo en algunos botones de cristal. Si la captura muestra al menos 4,5:1, el resultado va a una lista aparte, «to review», con un recuadro discontinuo. No hace fallar el test, pero la etiqueta tampoco aparece como limpia: tiene que mirarlo una persona. Cuenta la parte más clara del elemento, así que ahí pueden acabar problemas reales en filas con varios textos, textos de dos colores y degradados. A la misma lista van las cantidades, como `-$238.05`, que la auditoría considera ilegibles, los textos de los que avisa sin decir dónde están, como en los mapas, y los emojis que da por cortados, que muchas veces se ven enteros. Antes de iOS 26 van también los avisos de tamaño de texto sin posición, que la auditoría da en listas que están bien: con iOS 26 o posterior los resultados son mejores.
- El informe avisa si dos pantallas se ven iguales o si una tiene otra barra de navegación según la configuración: suele indicar que un paso no llegó a donde debía. Es habitual en apps que se reabren donde las dejaste.
- Pon a cada auditoría un nombre propio: los archivos del informe se llaman como ella, y un nombre repetido hace fallar el test.
- `ignore` descarta falsos positivos conocidos: `ignore: { $0.check == .contrast && $0.element == "Logo" }`.
- Los informes se adjuntan al resultado del test: HTML para personas, Markdown para agentes de código y JSON para otras herramientas. Para guardarlos también en una carpeta desde un simulador, define `TEST_RUNNER_A11Y_LABELS_OUTPUT=/una/carpeta` al llamar a `xcodebuild`.

## Qué hace fallar el test

| `finish(in: self, …)` | El test falla si | Para qué |
|---|---|---|
| Nada (`enforcing: .all`) | Hay cualquier fallo | Apps nuevas o sin fallos |
| `enforcing: .new(baseline: "main-baseline.json")` | Hay un fallo que no está en la lista | Apps que ya tienen fallos |
| `enforcing: .none` | Se contradice una etiqueta declarada | Leer el informe sin bloquear nada |

No hay un número máximo de fallos a propósito: uno nuevo y grave podría ocupar el lugar de otro ya arreglado sin que nadie lo notase.

### Apps que ya tienen fallos

Guarda una lista de fallos conocidos (*baseline*) para que el test falle solo con los **nuevos**:

```swift
try audit.finish(in: self, enforcing: .new(baseline: "main-baseline.json"))
```

Grábala una vez en un simulador con `TEST_RUNNER_A11Y_LABELS_RECORD=1`, revisa el archivo y súbelo junto al test. Quita las entradas a medida que las arregles. Un fallo es nuevo si aparece en otra pantalla, en otra configuración o en más elementos de los grabados. Los números de los textos se ignoran, para que un contador no parezca un fallo nuevo. La lista nunca justifica una etiqueta declarada.

La auditoría de Apple encuentra algunos fallos solo en algunas ejecuciones. Si el informe dice "No longer found" de uno que sigue ahí, añade a mano `"intermittent": true` a su entrada: el informe Markdown la muestra aparte y se conserva al grabar de nuevo. Nunca oculta un fallo que no esté en la lista, pero la entrada sigue aceptada hasta que la quites.

Lo que no puede ver: si se arregla un elemento y aparece otro en el mismo lugar, y solo se distinguen por un número o ninguno tiene nombre, cuenta como el mismo fallo. Sigue apareciendo en "Known issues" con su posición.

Con `.none`, el informe Markdown indica `NOT ENFORCED` cuando hay fallos, para que un test que pasa no se confunda con un resultado limpio.

## Agentes de código

[AGENTS.md](AGENTS.md) (en inglés) explica cómo añadir la auditoría a una app, aunque no tenga tests de UI, ejecutarla antes de cada pull request y actuar según el resultado. Indícale a tu agente que lo lea.

## Qué comprueba

| Etiqueta | Comprobación automática |
|---|---|
| VoiceOver | Detección de elementos, descripciones y rasgos (*traits*) |
| Voice Control | Detección de elementos y descripciones |
| Larger Text | Compatibilidad con Dynamic Type y texto cortado en AX3 |
| Sufficient Contrast | Contraste en modo claro y oscuro |
| Dark Interface | Pantallas que siguen claras en modo oscuro |
| Differentiate Without Color Alone, Reduced Motion, Captions, Audio Descriptions | Ninguna: solo revisión manual |

La mayoría de las comprobaciones usan `performAccessibilityAudit`, de Apple. La del modo oscuro y la correspondencia con las etiquetas son la interpretación que hace este proyecto de los criterios de Apple. También se avisa de las zonas táctiles pequeñas, pero no cuentan en contra de ninguna etiqueta. La detección de elementos no suele indicar dónde está el problema, así que pide una revisión en vez de hacer fallar el test: recorre esas pantallas con VoiceOver.

## CI: prepara antes el simulador

En un simulador nuevo, un test de UI puede pedir el modo oscuro sin que cambie nada en pantalla (observado con Xcode 27.3 e iOS 27.3). A11yLabelsAuditor lo detecta y se detiene con un error en lugar de culpar a tu app. Se evita cambiando la apariencia con `simctl` antes del test, que es lo que hace este script:

```sh
Scripts/prepare-simulator.sh <id del simulador>
```

Un aviso del sistema, como una petición de permiso, tapa la app y sigue ahí en los tests siguientes. A11yLabelsAuditor se detiene con un error que dice cuál es. Concede antes el permiso con `xcrun simctl privacy <id del simulador> grant <servicio> <id de la app>`, o responde al aviso en el test, la única forma con las notificaciones.

La auditoría de Apple también puede agotar el tiempo en una máquina lenta. A11yLabelsAuditor lo intenta tres veces en cada pantalla y después se detiene con un error que lo explica. Nunca da por buena una pantalla que no se pudo auditar.

## Desarrollo

```sh
swift test   # correspondencia con las etiquetas e informe
Scripts/prepare-simulator.sh <id del simulador>
xcodebuild test -project Demo/Demo.xcodeproj -scheme Demo -destination 'id=<id del simulador>'
```

La app de ejemplo tiene una variante con fallos de accesibilidad puestos a propósito y otra corregida. Los tests comprueban que los fallos de la primera se detectan y que la segunda sale limpia.

## Opiniones y problemas

Es una versión inicial, probada en pocas apps. Si avisa de algo que no es un problema, se le escapa alguno o te cuesta añadirla a tu app, [abre una incidencia](https://github.com/drizztneko/A11yLabelsAuditor/issues/new/choose), en español o en inglés.

## Licencia

[MIT](LICENSE) © Álvaro M. Romero Martínez. Proyecto no afiliado a Apple.
