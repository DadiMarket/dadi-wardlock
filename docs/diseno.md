# Diseño

Propuesta inicial. Nada de esto está implementado; lo marcado como **por comprobar** hay que probarlo en un servidor real.

## Identidad de una prenda

`modelo + tipo (componente o prop) + ranura + colección + índice local + textura`

La ropa base usa la colección `""`. En los props, `-1` significa que no lleva nada y se conserva tal cual.

El [manual de Cfx.re](https://docs.fivem.net/docs/scripting-manual/using-new-game-features/collection-based-natives/) describe los natives de colecciones. Solo existen en el cliente, así que el servidor no puede consultar el catálogo por su cuenta.

## Piezas

1. **Foto del catálogo.** Un cliente recorre las colecciones de los peds freemode masculino y femenino, y envía al servidor el orden de las colecciones y cuántas prendas tiene cada una por ranura. Solo la puede lanzar un administrador.
2. **Conversor.** Lógica pura, sin natives: con una foto, traduce de número global a colección + índice local, y al revés. Se puede probar fuera del juego.
3. **Adaptadores.** Leen y escriben el formato de cada sistema de ropa.
4. **Migración.** Con copia de seguridad, modo de simulación, informe y vuelta atrás.
5. **Corrección al cambiar el catálogo.** Compara la foto anterior con la actual y recalcula los números guardados.

## Límite principal

Un número global solo se puede interpretar con el catálogo que había cuando se guardó. **La foto hay que tomarla antes de actualizar o cambiar packs.** Si la ropa ya se movió, hay que arrancar un servidor con la build y los packs anteriores, y tomar la foto ahí.

Si unos registros se guardaron antes del cambio y otros después, una sola foto no sirve para todos.

## Qué no cubren las colecciones

Protegen frente a DLC nuevos, packs añadidos o quitados y cambios de orden. No protegen si el propio pack cambia por dentro:

- Se renombra la colección.
- Se quitan o insertan prendas en medio y se renumeran.
- Se unen varios packs en uno.

Para esos casos se plantea un **registro por hash**: identificar cada prenda por el contenido de sus archivos y detectar a dónde se movió. **Por comprobar:** si el recurso puede leer los archivos de `stream`, y si el hash sirve en packs con escrow.

## Sistemas de ropa

| Sistema | Dónde guarda | Nota |
| --- | --- | --- |
| illenium-appearance | `playerskins`, `player_outfits` | Su rama `main` ya maneja colecciones; faltaría cubrir datos y versiones antiguas |
| qb-clothing | `playerskins`, `player_outfits` | Mismas tablas, distinto formato |
| esx_skin / skinchanger | `users.skin`, uniformes en `job_grades` | Un campo por prenda (`torso_1`, `torso_2`) |

## Decisiones pendientes

- Qué sistema de ropa se soporta primero.
- Si el registro por hash entra en la primera versión.
- Si se vende con escrow o se publica abierto, y con qué licencia.
