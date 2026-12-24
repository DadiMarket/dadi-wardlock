# dadi-wardlock

Recurso para FiveM que evita que los jugadores pierdan su ropa cuando cambian los números de las prendas.

> **Estado: en diseño.** Todavía no hay código que instalar.

## El problema

FiveM identifica cada prenda con un número global, que es su posición en una lista única: ropa base, DLC oficiales y packs addon, uno detrás de otro. Los sistemas de ropa guardan ese número.

Si se añade un pack, se quita, se cambia el orden de carga o se sube la build del juego, la lista se mueve. El número guardado sigue siendo el mismo, pero ahora apunta a otra prenda.

| | Antes | Después de añadir un DLC con 20 prendas |
| --- | --- | --- |
| Chaqueta 12 del pack `mi_pack` | global 412 | global 432 |
| Lo que tiene guardado el jugador | 412 | 412, que ahora es otra prenda |

## La idea

Guardar cada prenda por su **colección** (el nombre interno del pack) y su **índice dentro de ella**, y calcular el número global en cada carga. `mi_pack` + `12` sigue siendo la misma chaqueta aunque se mueva todo lo demás.

## Qué hará

- Tomar una foto del catálogo de ropa del servidor.
- Convertir la ropa ya guardada usando esa foto.
- Corregir los números cuando el catálogo cambie.
- Avisar de las prendas que ya no existen, sin borrar lo que el jugador tenía.

El detalle está en [docs/diseno.md](docs/diseno.md).
