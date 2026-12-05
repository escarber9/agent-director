---
name: guardar-progreso
description: Guarda el avance en PLAN.md (mapa de fases) y PROGRESO.md (fase actual) para retomar en una sesión nueva. Úsala al empezar un trabajo largo (crear PLAN.md), al terminar una fase o tarea importante, cuando el límite de 5 horas pase del 80%, o cuando el usuario escriba /guardar-progreso. Al empezar una sesión nueva con "continúa", lee PLAN.md y PROGRESO.md.
---

# Guardar progreso

Dos archivos en la raíz del proyecto. Ninguno lleva código pegado.

## PLAN.md — el mapa (solo para trabajos largos)
Se escribe una vez al inicio. Después solo se marcan casillas o se ajustan fases.

```
# Plan: <nombre del trabajo>

Objetivo: <una línea>

- [x] Fase 1: <nombre> — <una línea>
- [ ] Fase 2: <nombre> — <una línea>   ← actual
- [ ] Fase 3: <nombre> — <una línea>
```

Cada fase debe caber en una sola sesión. Si una fase es grande, divídela.

## PROGRESO.md — la fase actual (siempre corto, máx ~15 líneas)
Se reemplaza entero cada vez.

```
# Progreso — <fecha y hora>

Fase actual: <número y nombre>

## Hecho en esta fase
- ...

## Falta en esta fase
- ...

## Archivos clave
- ruta/archivo — para qué

## Próximo paso
<lo primero que hay que hacer al retomar>
```

## Al terminar una fase
1. Marca la casilla en PLAN.md y mueve "← actual" a la siguiente.
2. Reemplaza PROGRESO.md con la nueva fase (vacía).
3. Haz un commit de git: `Fase N: <nombre>`.
4. Si PLAN.md pasa de ~15 fases, mover las fases terminadas a HISTORIAL.md (una línea cada una) y dejar en PLAN.md solo una línea "Fases 1-N terminadas: ver HISTORIAL.md". HISTORIAL.md no se lee al retomar.
5. Si el proyecto no tiene remoto (`git remote -v` vacío), recordar al usuario en una línea que conviene subirlo a GitHub privado como respaldo. Nunca hacer push sin que lo pida.
6. Dile al usuario en una línea que la fase quedó guardada. Solo sugiere abrir una sesión nueva si la memoria del chat pasa del ~80% del límite de compactación (o si se guardó por el límite de 5 horas); si no, se sigue en este chat.

## Al retomar
Si el usuario abre una sesión nueva y dice "continúa", lee PLAN.md y PROGRESO.md, y sigue desde "Próximo paso" sin volver a explorar todo el proyecto. Trabaja solo la fase actual.
