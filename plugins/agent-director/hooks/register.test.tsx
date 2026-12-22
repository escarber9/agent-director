import { expect, test } from 'claude-code/testing'

import {
  rutaRegistro,
  rutaLimite,
  reinicioCincoHoras,
  debeEscribirLimite,
  debeCancelarRelojCache,
  cacheAlAbrir,
  armarLineas,
  armarCuerpo,
  barra,
  avisoLineas,
  filasFlujo,
  lineasActividad,
  marcarPaso,
  pasoDeHerramienta,
  esInterna,
  nombreCorto,
  colorAnillo,
  datosCabecera,
  svgAnillo,
  colorLimite,
  etiquetaHerramienta,
  iniciarHerramienta,
  iniciarTurno,
  esTurnoAutomatico,
  entradaDelTurno,
  limiteCincoHoras,
  hayEnCurso,
  mmss,
  purgarActivos,
  terminarHerramienta,
  terminarTurno,
  esLanzamientoAsync,
  marcarAsync,
  idAsyncDeInforme,
  horaLocal,
  duracionLarga,
  datosMemoria,
  datosCache,
  debeAvisarCache,
  renovarCache,
  minutosCache,
  lineaResumen,
  svgBarra,
  umbralesCtx,
  valorAjuste,
  umbralesEnTokens,
  limiteCompactacion,
  pedirUso,
  terminarUso,
  CTL_USO_INICIAL,
  fijarIdioma,
  resolverIdioma,
  tx,
  umbralRojo,
} from './register'

// register() toma el idioma de la PC (en el CI, inglés) y corre en un módulo aparte del que importa la prueba,
// así que las pruebas que montan el panel aceptan el texto en ambos idiomas. Los textos exactos de cada idioma
// se comprueban con fijarIdioma y funciones puras (prueba "idioma en").
const ES_EN = (es: string, en: string): RegExp => new RegExp(`^(${es}|${en})$`)

// Respuesta de $.fs.stat de un archivo con ese tamaño.
const stat = (size: number) => ({ kind: 'file' as const, size, mtimeMs: 0, isLink: false })

const PANE = {
  plugin: 'agent-director',
  component: 'Pane',
  requestId: 'auditoria',
  surface: 'desktop',
  props: {
    title: 'Auditoría',
    isFocused: false,
    bodyColumns: 40,
    placement: 'dock',
    scroll: { offset: 0, bodyRows: 20 },
    view: {},
  },
} as const

test('sin registro: monta con las 5 filas del flujo y sin secciones viejas', async $ => {
  const ui = await $.ui.mount(PANE)

  for (const p of ['Explore', 'implementer', 'tester', 'reviewer', 'commit']) {
    expect((await ui.find({ type: 'Text', text: p }))?.text).toBe(p)
  }
  expect(await ui.find({ type: 'Text', text: /Flujo|Flow/ })).toBeTruthy()
  for (const viejo of [/Revisión/, /Cambios/, /Bloqueos/, /anteriores/, /📁/]) {
    expect(await ui.find({ type: 'Text', text: viejo })).toBeFalsy()
  }
  await ui.unmount()
})

test('con un registro con falta muestra el aviso rojo', async ($, on) => {
  const linea = JSON.stringify({
    session_id: 'sesion-1',
    ts: '2026-12-01T10:00:00',
    estado: 'terminado',
    pasos: [
      { paso: 'tester', estado: 'falta', motivo: 'sin usar' },
      { paso: 'reviewer', estado: 'omitido', motivo: 'solo diseño' },
    ],
    avisado: true,
    bloqueos: [],
  })
  const datos = `${linea}
`

  on('command.register', () => ({ value: { command: 'auditoria' } }))
  on('ui.open', () => ({ value: { isPlaced: true } }))
  on('session.id', () => ({ value: 'sesion-1' }))
  on('fs.stat', () => ({ value: stat(datos.length) }))
  on('fs.read', () => ({ value: datos }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))

  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })

  const ui = await $.ui.mount(PANE)

  expect((await ui.find({ type: 'Text', text: /Falta tester|Missing tester/ }))?.text).toMatch(ES_EN('✗ Falta tester · avisado al líder', '✗ Missing tester · leader notified'))
  expect((await ui.find({ type: 'Text', text: /solo diseño/ }))?.text).toContain('solo diseño')
  await ui.unmount()
})

const BASE = {
  entradas: [], ultimoMs: 0, trabajando: false, turnoInicio: 0, ultimoInicio: 0, activos: [],
  hechos: [], flujo: [], tokens: 0, limite5h: -1, tick: 0,
}

test('mmss formatea el tiempo del turno', async () => {
  expect(mmss(0)).toBe('0:00')
  expect(mmss(75_000)).toBe('1:15')
})

test('estado: en espera vs trabajando con punto que late', async () => {
  expect(armarLineas(BASE, 0)[0]?.texto).toBe('⚪ En espera')
  const t = iniciarTurno(BASE, 1000)
  expect(armarLineas(t, 66_000)[0]?.texto).toBe('● Trabajando · 1:05')
  expect(armarLineas({ ...t, tick: 1 }, 66_000)[0]?.texto).toBe('○ Trabajando · 1:05')
  expect(terminarTurno(t).trabajando).toBe(false)
})

test('herramientas en curso, historial con ✓ y máximo 8', async () => {
  let v = iniciarTurno(BASE, 1000)
  v = iniciarHerramienta(v, { id: 'a', etiqueta: 'Edit panel.tsx', inicio: 0 })
  expect(armarLineas(v, 7000).map(l => l.texto)).toContain('● Edit panel.tsx · 7s')
  for (let i = 0; i < 10; i++) {
    v = iniciarHerramienta(v, { id: `h${i}`, etiqueta: `T${i}`, inicio: 0 })
    v = terminarHerramienta(v, `h${i}`, 2000)
  }
  expect(v.hechos).toHaveLength(8)
  expect(armarLineas(v, 0).map(l => l.texto)).toContain('✓ T9 · 2s')
  expect(purgarActivos(v, 31 * 60 * 1000).activos).toHaveLength(0)
})

test('consumo: barra y colores por umbral', async () => {
  expect(barra(50)).toBe('█████░░░░░')
  expect(colorLimite(79)).toBeUndefined()
  expect(colorLimite(85)).toBe('yellow')
  expect(colorLimite(95)).toBe('red')
  expect(limiteCincoHoras([{ kind: 'seven_day', percentUsed: 1 }, { kind: 'five_hour', percentUsed: 42 }])).toBe(42)
  expect(limiteCincoHoras([])).toBe(-1)
  const l = armarLineas({ ...BASE, tokens: 123_000, limite5h: 92 }, 0).map(x => x.texto)
  expect(l.some(x => x.includes('Memoria 123k'))).toBe(true)
  expect(l.some(x => x.includes('92%'))).toBe(true)
})


test('reloj: se decide con el estado más reciente (sin carrera)', async () => {
  let v = iniciarHerramienta(BASE, { id: 'a', etiqueta: 'x', inicio: 0 })
  v = terminarHerramienta(v, 'a', 1000)
  expect(hayEnCurso(v)).toBe(false)
  // una herramienta nueva llega antes de cancelar: el estado nuevo manda
  v = iniciarHerramienta(v, { id: 'b', etiqueta: 'y', inicio: 2000 })
  expect(hayEnCurso(v)).toBe(true)
})

test('etiquetaHerramienta: etiquetas limpias de una línea', async () => {
  expect(etiquetaHerramienta({ tool: 'Agent', subagent_type: 'implementer', description: 'panel' })).toBe('implementer · panel')
  expect(etiquetaHerramienta({ tool: 'Bash', command: 'rm -rf x', description: 'Correr pruebas' })).toBe('Correr pruebas')
  expect(etiquetaHerramienta({ tool: 'Edit', file_path: 'C:/a/panel.tsx' })).toBe('Editar panel.tsx')
  expect(etiquetaHerramienta({ tool: 'Read', file_path: 'C:/a/x.ts' })).toBe('Leer x.ts')
  expect(etiquetaHerramienta({ tool: 'Write', file_path: 'x.ts' })).toBe('Escribir x.ts')
  expect(etiquetaHerramienta({ tool: 'Grep', pattern: 'foo' })).toBe('Buscar foo')
  const larga = etiquetaHerramienta({ tool: 'Bash', description: 'x'.repeat(80) })
  expect(larga.length).toBe(26)
  expect(larga.endsWith('…')).toBe(true)
})

test('anillo: color por umbral y svg con/sin giro', async () => {
  expect(colorAnillo(50)).toBe('#3fb950')
  expect(colorAnillo(80)).toBe('#d29922')
  expect(colorAnillo(90)).toBe('#f85149')
  expect(svgAnillo(42, true)).toContain('animateTransform')
  expect(svgAnillo(42, false)).not.toContain('animateTransform')
  expect(svgAnillo(42, false)).toContain('42%')
  const sinDato = svgAnillo(-1, false)
  expect(sinDato).toContain('—')
  expect(sinDato).not.toContain('stroke-dasharray')
})

test('cabecera: textos de estado, tiempo y tokens', async () => {
  const t = iniciarTurno({ ...BASE, tokens: 150_000, limite5h: 41.6 }, 0)
  const c = datosCabecera(t, 65_000)
  expect(c).toMatchObject({ estado: 'Trabajando', tiempo: '1:05', pct: 42, memoria: { texto: '150k' } })
  expect(datosCabecera(BASE, 0)).toMatchObject({ estado: 'En espera', tiempo: '', ultimo: '', tardo: '' })
  expect(datosCabecera(BASE, 0).memoria).toBeUndefined()
})

test('desktop dibuja la cabecera con Svg animado mientras se trabaja', async ($, on) => {
  on('command.register', () => ({ value: { command: 'auditoria' } }))
  on('ui.open', () => ({ value: { isPlaced: true } }))
  on('session.id', () => ({ value: 's' }))
  on('fs.stat', () => ({ value: stat(0) }))
  on('fs.read', () => ({ value: '' }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })
  const ui = await $.ui.mount(PANE)
  expect((await ui.find({ type: 'Text', text: /En espera|Idle/ }))?.text).toMatch(ES_EN('En espera', 'Idle'))
  await ui.unmount()
})

test('terminal: monta sin size/weight y sin refusar el árbol', async ($, on) => {
  on('command.register', () => ({ value: { command: 'auditoria' } }))
  on('ui.open', () => ({ value: { isPlaced: true } }))
  on('session.id', () => ({ value: 's' }))
  on('fs.stat', () => ({ value: stat(0) }))
  on('fs.read', () => ({ value: '' }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  await $.session.start({ cwd: '/', surface: 'terminal', isInteractive: true })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal' })
  expect((await ui.find({ type: 'Text', text: /En espera|Idle/ }))?.text).toMatch(ES_EN('⚪ En espera', '⚪ Idle'))
  await ui.unmount()
})

test('herramientas internas se ocultan y los MCP pierden el prefijo', async () => {
  for (const n of ['SubagentHandback', 'ToolSearch', 'SendMessage', 'TaskStop', 'mcp__ccd_session__update_plan', 'mcp__visualize__read_me']) {
    expect(esInterna(n)).toBe(true)
  }
  for (const n of ['Bash', 'Edit', 'Agent', 'WebSearch', 'mcp__claude-in-chrome__navigate']) {
    expect(esInterna(n)).toBe(false)
  }
  expect(nombreCorto('mcp__claude-in-chrome__navigate')).toBe('navigate')
  expect(etiquetaHerramienta({ tool: 'mcp__srv__buscar', query: 'hola' })).toBe('buscar hola')
})

test('turno nuevo vacía la actividad y en espera guarda el último tiempo', async () => {
  let v = iniciarTurno(BASE, 1000)
  v = iniciarHerramienta(v, { id: 'a', etiqueta: 'Leer x', inicio: 0 })
  v = terminarHerramienta(v, 'a', 1000)
  expect(v.hechos).toHaveLength(1)
  const fin = terminarTurno(v, 84_000)
  expect(fin.hechos).toHaveLength(1)
  expect(fin.ultimoMs).toBe(83_000)
  expect(fin.ultimoFin).toBe(84_000)
  const cab = datosCabecera(fin, 90_000)
  expect(cab.ultimo).toBe(`Última respuesta: ${horaLocal(84_000)}`)
  expect(cab.tardo).toBe('tardó 1 min 23 s')
  expect(iniciarTurno(fin, 100_000).hechos).toHaveLength(0)
})

test('actividad sin barras: hechos grises y subagente con sangría', async () => {
  const v = {
    ...BASE,
    hechos: [{ etiqueta: 'Leer b', seg: 2, sub: true }, { etiqueta: 'Leer a', seg: 1 }],
  }
  const t = armarCuerpo(v, 0).map(l => l.texto)
  expect(t).toContain('✓ Leer a · 1s')
  expect(t).toContain('  ✓ Leer b · 2s')
  expect(t.some(x => x.includes('│'))).toBe(false)
})

const ENT = { ts: '2026-12-01T10:00:00', estado: 'terminado', avisado: false, bloqueos: [] as string[] }
const pasoR = (paso: string, estado: string, motivo = '') => ({ paso, estado, motivo })

test('filas del flujo: siempre 5, en orden, y estado según el auditor', async () => {
  const vacio = filasFlujo(BASE)
  expect(vacio.map(f => f.paso)).toEqual(['Explore', 'implementer', 'tester', 'reviewer', 'commit'])
  expect(vacio.every(f => f.estado === 'pendiente')).toBe(true)
  const v = {
    ...BASE,
    flujo: [{ paso: 'implementer', seg: 42 }],
    entradas: [{ ...ENT, pasos: [
      pasoR('Explore', 'na'), pasoR('implementer', 'ok'), pasoR('tester', 'omitido', 'solo diseño'),
      pasoR('reviewer', 'falta', 'sin usar'), pasoR('commit', 'ok'),
    ] }],
  }
  const f = filasFlujo(v)
  expect(f[0]).toMatchObject({ estado: 'na' })
  expect(f).toHaveLength(5)
  expect(f[1]).toMatchObject({ estado: 'ok', seg: 42 })
  expect(f[2]).toMatchObject({ estado: 'omitido', motivo: 'solo diseño' })
  expect(f[3]).toMatchObject({ estado: 'falta' })
  expect(f[4]).toMatchObject({ estado: 'ok' })
})

test('filas en vivo: en curso con tool.call de Agent y commit; hecho con duración', async () => {
  let v = iniciarTurno({ ...BASE, entradas: [{ ...ENT, pasos: [pasoR('tester', 'falta')] }] }, 0)
  expect(filasFlujo(v)[2]).toMatchObject({ estado: 'pendiente' })
  v = iniciarHerramienta(v, { id: 'a', etiqueta: 'x', inicio: 0, paso: 'tester' })
  v = iniciarHerramienta(v, { id: 'c', etiqueta: 'y', inicio: 0, paso: 'commit' })
  expect(filasFlujo(v)[2]).toMatchObject({ estado: 'curso' })
  expect(filasFlujo(v)[4]).toMatchObject({ estado: 'curso' })
  expect(armarCuerpo(v, 0).map(l => l.texto)).toContain('◌ tester…')
  v = terminarHerramienta(v, 'a', 7000)
  expect(filasFlujo(v)[2]).toMatchObject({ estado: 'ok', seg: 7 })
  expect(armarCuerpo(v, 0).map(l => l.texto)).toContain('✓ tester · 7s')
  expect(marcarPaso(v, undefined, 1)).toBe(v)
  expect(iniciarTurno(terminarTurno(v), 9).flujo).toHaveLength(0)
})

test('pasoDeHerramienta reconoce agentes, git commit', async () => {
  expect(pasoDeHerramienta({ tool: 'Agent', subagent_type: 'Explore' })).toBe('Explore')
  expect(pasoDeHerramienta({ tool: 'Agent', subagent_type: 'reviewer' })).toBe('reviewer')
  expect(pasoDeHerramienta({ tool: 'Agent', subagent_type: 'general-purpose' })).toBeUndefined()
  expect(pasoDeHerramienta({ tool: 'Bash', command: 'git add -A && git commit -m x' })).toBe('commit')
  expect(pasoDeHerramienta({ tool: 'Bash', command: 'git status' })).toBeUndefined()
  expect(pasoDeHerramienta({ tool: 'mcp__ccd_session_mgmt__get_usage' })).toBeUndefined()
})

test('aviso solo con falta, con avisado/sin avisar y línea de bloqueos', async () => {
  const sinFalta = { ...BASE, entradas: [{ ...ENT, pasos: [pasoR('tester', 'omitido', 'x'), pasoR('commit', 'ok')] }] }
  expect(avisoLineas(sinFalta)).toEqual([])
  const con = (avisado: boolean, bloqueos: string[]) => ({ ...BASE, entradas: [{ ...ENT, avisado, bloqueos, pasos: [pasoR('tester', 'falta'), pasoR('commit', 'falta')] }] })
  expect(avisoLineas(con(true, []))).toEqual(['✗ Falta tester, commit · avisado al líder'])
  expect(avisoLineas(con(false, []))).toEqual(['✗ Falta tester, commit · sin avisar'])
  expect(avisoLineas(con(true, ['a', 'b']))[1]).toBe('⚠ 2 acción(es) bloqueada(s) por hooks')
  expect(avisoLineas({ ...con(true, []), trabajando: true })).toEqual([])
})

test('actividad: máximo 3 líneas y sin secciones viejas', async () => {
  const hechos = [1, 2, 3, 4, 5].map(i => ({ etiqueta: `H${i}`, seg: i }))
  const v = { ...BASE, hechos }
  expect(lineasActividad(v, 0)).toHaveLength(3)
  const t = armarCuerpo(v, 0).map(l => l.texto)
  expect(t).toContain('Flujo')
  expect(t).toContain('Actividad')
  for (const viejo of ['Revisión', 'Cambios', 'Bloqueos', 'Auditorías anteriores']) {
    expect(t.some(x => x.includes(viejo))).toBe(false)
  }
  expect(armarCuerpo(BASE, 0).map(l => l.texto)).not.toContain('Actividad')
})

test('iniciarTurno reinicia turnoInicio, hechos y flujo aunque ya estuviera trabajando', async () => {
  let v = iniciarTurno(BASE, 1000)
  v = marcarPaso({ ...v, hechos: [{ etiqueta: 'x', seg: 1 }] }, 'tester', 3)
  const n = iniciarTurno(v, 5000)
  expect(n).toMatchObject({ trabajando: true, turnoInicio: 5000, ultimoInicio: 5000 })
  expect(n.hechos).toHaveLength(0)
  expect(n.flujo).toHaveLength(0)
  expect(terminarTurno(n, 6000).ultimoInicio).toBe(5000)
})

test('esTurnoAutomatico: vacío y notificaciones sí, texto normal no', async () => {
  expect(esTurnoAutomatico('')).toBe(true)
  expect(esTurnoAutomatico('  \n')).toBe(true)
  expect(esTurnoAutomatico('<task-notification>x</task-notification>')).toBe(true)
  expect(esTurnoAutomatico('[SYSTEM NOTIFICATION] algo')).toBe(true)
  expect(esTurnoAutomatico('Another Claude session sent a message: hola')).toBe(true)
  expect(esTurnoAutomatico('arregla el panel por favor')).toBe(false)
})

test('turno automático conserva flujo, hechos y ultimoInicio; el normal los reinicia', async () => {
  let v = iniciarTurno(BASE, 1000)
  v = marcarPaso({ ...v, hechos: [{ etiqueta: 'x', seg: 1 }] }, 'tester', 3)
  const fin = terminarTurno(v, 2000)
  const a = iniciarTurno(fin, 5000, true)
  expect(a).toMatchObject({ trabajando: true, turnoInicio: 5000, ultimoInicio: 1000 })
  expect(a.flujo).toEqual([{ paso: 'tester', seg: 3 }])
  expect(a.hechos).toHaveLength(1)
  const n = iniciarTurno(fin, 5000, false)
  expect(n.flujo).toHaveLength(0)
  expect(n.ultimoInicio).toBe(5000)
})

test('entradas con ts anterior al último turno se ignoran: filas pendientes y sin aviso', async () => {
  const vieja = { ...ENT, ts: '2026-12-01T10:00:00Z', avisado: true, pasos: [pasoR('tester', 'falta')] }
  const antes = Date.parse('2026-12-01T10:00:00Z')
  const sinTrabajo = { ...BASE, entradas: [vieja], ultimoInicio: antes + 60_000 }
  expect(entradaDelTurno(sinTrabajo)).toBeUndefined()
  expect(avisoLineas(sinTrabajo)).toEqual([])
  expect(filasFlujo(sinTrabajo).every(f => f.estado === 'pendiente')).toBe(true)
  const delTurno = { ...BASE, entradas: [vieja], ultimoInicio: antes - 60_000 }
  expect(avisoLineas(delTurno)).toHaveLength(1)
  expect(filasFlujo(delTurno)[2]).toMatchObject({ estado: 'falta' })
  expect(entradaDelTurno({ ...BASE, entradas: [vieja] })).toBe(vieja)
})

test('agente en segundo plano: sigue en curso (◌) tras fin de turno hasta su informe', async () => {
  expect(esLanzamientoAsync({ text: 'Async agent launched successfully. agentId: x' })).toBe(true)
  expect(esLanzamientoAsync({ result: { status: 'async_launched' } })).toBe(true)
  expect(esLanzamientoAsync({ text: 'listo' })).toBe(false)
  expect(esLanzamientoAsync(undefined)).toBe(false)
  let v = iniciarTurno({ ...BASE, entradas: [{ ...ENT, pasos: [pasoR('tester', 'falta')] }] }, 0)
  v = iniciarHerramienta(v, { id: 'a', etiqueta: 'tester · probar', inicio: 0, agente: true, paso: 'tester' })
  v = iniciarHerramienta(v, { id: 'b', etiqueta: 'Read x', inicio: 0 })
  v = marcarAsync(v, 'a')
  v = terminarHerramienta(v, 'b', 1000)
  expect(v.activos.map(a => a.id)).toEqual(['a'])
  expect(v.hechos.map(h => h.etiqueta)).toEqual(['Read x'])
  v = terminarTurno(v, 5000)
  expect(v.activos.map(a => a.id)).toEqual(['a'])
  expect(hayEnCurso(v)).toBe(true)
  expect(filasFlujo(v)[2]).toMatchObject({ estado: 'curso' })
  expect(datosCabecera(v, 6000).estado).not.toBe('En espera')
  expect(armarLineas(v, 6000)[0]?.texto).toMatch(/Agentes en curso \(1\)/)
  expect(purgarActivos(v, 31 * 60 * 1000).activos).toHaveLength(1)
  expect(idAsyncDeInforme(v, undefined, 'tester')).toBe('a')
  expect(idAsyncDeInforme(v, 'a', 'x')).toBe('a')
  expect(idAsyncDeInforme(v, 'z', 'otro')).toBeUndefined()
  v = terminarHerramienta(v, 'a', 9000)
  expect(v.activos).toHaveLength(0)
  expect(v.flujo.some(f => f.paso === 'tester')).toBe(true)
  expect(datosCabecera(v, 0).estado).toBe('En espera')
})

test('agente async: al terminar tras fin de turno, un turno nuevo sin herramientas conserva tester ✓ y la actividad', async () => {
  let v = iniciarTurno(BASE, 0)
  v = iniciarHerramienta(v, { id: 'r', etiqueta: 'Read x', inicio: 0 })
  v = terminarHerramienta(v, 'r', 1000)
  v = iniciarHerramienta(v, { id: 'a', etiqueta: 'tester · probar', inicio: 2000, agente: true, paso: 'tester' })
  v = marcarAsync(v, 'a')
  v = terminarTurno(v, 3000)
  // agent.report: termina fuera de turno
  v = terminarHerramienta(v, 'a', 62_000)
  // el informe arranca un turno nuevo del líder, sin herramientas
  v = iniciarTurno(v, 63_000)
  v = terminarTurno(v, 70_000)
  expect(filasFlujo(v)[2]).toMatchObject({ estado: 'ok', seg: 60 })
  const act = lineasActividad(v, 70_000)
  expect(act.length).toBeGreaterThan(0)
  expect(act.map(l => l.texto).join('|')).toContain('✓ tester · probar · 60s')
  // un turno posterior ya no hereda nada del anterior
  expect(iniciarTurno(v, 80_000).flujo).toHaveLength(0)
  // sin herencia, la actividad conserva lo del turno previo mientras el nuevo está vacío
  let w = iniciarHerramienta(iniciarTurno(BASE, 0), { id: 'x', etiqueta: 'Leer y', inicio: 0 })
  w = iniciarTurno(terminarTurno(terminarHerramienta(w, 'x', 2000), 5000), 9000)
  expect(w.hechos).toHaveLength(0)
  expect(lineasActividad(w, 9500).map(l => l.texto).join('')).toContain('Leer y')
})

const hora = (h: number, m: number): number => new Date(2026, 11, 2, h, m).getTime()
const MIN = 60_000

test('horaLocal: formato de 12 h', async () => {
  expect(horaLocal(hora(13, 5))).toBe('1:05\u00a0p.\u00a0m.')
  expect(horaLocal(hora(0, 7))).toBe('12:07\u00a0a.\u00a0m.')
  expect(horaLocal(hora(12, 0))).toBe('12:00\u00a0p.\u00a0m.')
  expect(horaLocal(hora(9, 30))).toBe('9:30\u00a0a.\u00a0m.')
})

test('duracionLarga: segundos, minutos y segundos', async () => {
  expect(duracionLarga(12_000)).toBe('12 s')
  expect(duracionLarga(59_999)).toBe('59 s')
  expect(duracionLarga(65_000)).toBe('1 min 5 s')
  expect(duracionLarga(120_000)).toBe('2 min')
})

test('cabecera: última respuesta en dos líneas y oculta sin turno', async () => {
  const fin = terminarTurno(iniciarTurno(BASE, hora(13, 4)), hora(13, 5))
  const c = datosCabecera(fin, hora(13, 6))
  expect(c.ultimo).toBe('Última respuesta: 1:05\u00a0p.\u00a0m.')
  expect(c.tardo).toBe('tardó 1 min')
  expect(datosCabecera(BASE, 0).ultimo).toBe('')
})

test('memoria: con y sin tamaño total', async () => {
  expect(datosMemoria({ ...BASE, tokens: 81_000, ventana: 400_000 })).toEqual({
    titulo: 'Memoria del chat',
    texto: '81k de 400k · 20%',
    pct: 20,
    nivel: 'normal',
    color: '#3fb950',
  })
  const sin = datosMemoria({ ...BASE, tokens: 81_000 })
  expect(sin?.texto).toBe('81k')
  expect(sin?.pct).toBeUndefined()
  expect(datosMemoria(BASE)).toBeUndefined()
  expect(svgBarra(50)).toContain('width="60.0"')
})

test('caché: verde, amarillo, caducada y texto con tokens reales', async () => {
  const v = renovarCache({ ...BASE, tokens: 81_000 }, 0, 60)
  expect(datosCache(v, 13 * MIN)).toMatchObject({ texto: 'Caché: 47 min', color: 'success', caducada: false })
  expect(datosCache(v, 50 * MIN)).toMatchObject({ texto: 'Caché: 10 min', color: 'success' })
  expect(datosCache(v, 51 * MIN)).toMatchObject({ texto: 'Caché: 9 min', color: 'warning' })
  expect(datosCache(v, 60 * MIN)).toMatchObject({
    texto: 'Caché caducada',
    detalle: 'El próximo mensaje relee los 81k completos',
    color: 'error',
    caducada: true,
  })
  expect(datosCache(BASE, 0)).toBeUndefined()
})

test('caché: se renueva tras turn.step y se oculta en turno', async () => {
  let v = renovarCache(BASE, 0, 60)
  v = renovarCache(v, 30 * MIN, 60)
  expect(datosCache(v, 31 * MIN)?.texto).toBe('Caché: 59 min')
  expect(datosCache(iniciarTurno(v, 31 * MIN), 31 * MIN)).toBeUndefined()
  expect(datosCache(terminarTurno(iniciarTurno(v, 31 * MIN), 32 * MIN), 32 * MIN)?.texto).toBe('Caché: 58 min')
})

test('caché: aviso de 5 min una sola vez por periodo', async () => {
  const v = renovarCache(BASE, 0, 60)
  expect(debeAvisarCache(v, 54 * MIN)).toBe(false)
  expect(debeAvisarCache(v, 55 * MIN)).toBe(true)
  expect(debeAvisarCache({ ...v, cacheAviso: true }, 56 * MIN)).toBe(false)
  expect(debeAvisarCache(v, 61 * MIN)).toBe(false)
  expect(debeAvisarCache(iniciarTurno(v, 0), 56 * MIN)).toBe(false)
  expect(renovarCache({ ...v, cacheAviso: true }, 70 * MIN, 60).cacheAviso).toBe(false)
})

test('AUDIT_CACHE_MIN: valor válido, vacío o inválido', async () => {
  expect(minutosCache(undefined)).toBe(60)
  expect(minutosCache('')).toBe(60)
  expect(minutosCache('abc')).toBe(60)
  expect(minutosCache('-5')).toBe(60)
  expect(minutosCache('5')).toBe(5)
  expect(renovarCache(BASE, 0, minutosCache('5')).cacheFin).toBe(5 * MIN)
})

test('terminal: línea resumen corta', async () => {
  const v = renovarCache(
    { ...terminarTurno(iniciarTurno(BASE, hora(13, 4) - 7000), hora(13, 5)), tokens: 81_000, ventana: 400_000 },
    hora(13, 5),
    60,
  )
  const t = lineaResumen(v, hora(13, 5) + 13 * MIN)
  expect(t).toBe('Últ. 1:05\u00a0p.\u00a0m. (1 min 7 s) · Memoria 81k/400k · Caché 47 min')
  expect(lineaResumen({ ...v, ventana: undefined }, hora(13, 5) + 13 * MIN)).toContain('Memoria 81k ·')
  expect(lineaResumen(BASE, 0)).toBe('')
})

test('ruta del registro: env, home y respaldo', async () => {
  expect(rutaRegistro({ AUDIT_REGISTRO: 'X/r.jsonl', USERPROFILE: 'C:/u' }, 'R')).toBe('X/r.jsonl')
  expect(rutaRegistro({ USERPROFILE: 'C:/u/' }, 'R')).toBe('C:/u/.claude/auditoria/registro.jsonl')
  expect(rutaRegistro({ HOME: '/home/a' }, 'R')).toBe('/home/a/.claude/auditoria/registro.jsonl')
  expect(rutaRegistro(undefined, 'R')).toBe('R')
  expect(rutaRegistro({ USERPROFILE: 'C:\\u\\' }, 'R')).toBe('C:\\u/.claude/auditoria/registro.jsonl')
  expect(rutaRegistro({ CLAUDE_CONFIG_DIR: 'D:\\cfg\\' }, 'R')).toBe('D:\\cfg/auditoria/registro.jsonl')
  expect(rutaRegistro({ CLAUDE_CONFIG_DIR: 'D:/cfg/', USERPROFILE: 'C:/u' }, 'R')).toBe('D:/cfg/auditoria/registro.jsonl')
})

test('reloj de caché: no se cancela en turno ni con caché vigente', async () => {
  const v = renovarCache(BASE, 0, 60)
  expect(debeCancelarRelojCache(v, 10 * MIN)).toBe(false)
  expect(debeCancelarRelojCache(v, 61 * MIN)).toBe(true)
  expect(debeCancelarRelojCache(iniciarTurno(v, 0), 61 * MIN)).toBe(false)
  expect(debeCancelarRelojCache(BASE, 0)).toBe(true)
})

test('caché al abrir: futura rearma, pasada se limpia', async () => {
  const v = renovarCache(BASE, 0, 60)
  expect(cacheAlAbrir(v, 10 * MIN)).toEqual({ vista: v, rearmar: true })
  const r = cacheAlAbrir(v, 70 * MIN)
  expect(r.rearmar).toBe(false)
  expect(r.vista.cacheFin).toBeUndefined()
  expect(datosCache(r.vista, 70 * MIN)).toBeUndefined()
  expect(cacheAlAbrir(BASE, 0).rearmar).toBe(false)
})

test('aviso de caché: no con duración total de 5 min o menos', async () => {
  const v = renovarCache(BASE, 0, 5)
  expect(debeAvisarCache(v, 1 * MIN, 5)).toBe(false)
  expect(debeAvisarCache(renovarCache(BASE, 0, 6), 2 * MIN, 6)).toBe(true)
})

const U0 = umbralesCtx({})
const mem = (tokens: number, ventana?: number, u = U0) => datosMemoria({ ...BASE, tokens, ventana }, u)

test('memoria: límite 400k avisa en 320k (80%) y 360k (90%)', async () => {
  expect(mem(319_000, 400_000)?.nivel).toBe('normal')
  expect(mem(320_000, 400_000)?.nivel).toBe('aviso')
  expect(mem(359_999, 400_000)?.nivel).toBe('aviso')
  expect(mem(360_000, 400_000)?.nivel).toBe('cambio')
  const a = mem(185_000, 400_000)
  expect(a?.texto).toBe('185k de 400k · 46%')
  expect(a?.color).toBe('#3fb950')
  expect(mem(330_000, 400_000)?.color).toBe('#d29922')
  expect(mem(330_000, 400_000)?.aviso).toContain('Chat largo')
  expect(mem(380_000, 400_000)?.color).toBe('#f85149')
  expect(mem(380_000, 400_000)?.aviso).toContain('/agent-director:guardar-progreso')
  expect(svgBarra(55, '#d29922')).toContain('fill="#d29922"')
})

test('memoria: límite 200k avisa en 160k (80%) y 180k (90%)', async () => {
  expect(mem(159_000, 200_000)?.nivel).toBe('normal')
  expect(mem(160_000, 200_000)?.nivel).toBe('aviso')
  expect(mem(179_999, 200_000)?.nivel).toBe('aviso')
  expect(mem(180_000, 200_000)?.nivel).toBe('cambio')
})

test('memoria: límite 1M avisa en 800k y 900k', async () => {
  expect(mem(799_000, 1_000_000)?.nivel).toBe('normal')
  expect(mem(800_000, 1_000_000)?.nivel).toBe('aviso')
  expect(mem(900_000, 1_000_000)?.nivel).toBe('cambio')
})

test('memoria: sin límite no hay avisos ni barra', async () => {
  const sin = mem(150_000)
  expect(sin?.texto).toBe('150k')
  expect(sin?.pct).toBeUndefined()
  expect(sin?.aviso).toBeUndefined()
  expect(mem(250_000)?.nivel).toBe('normal')
  expect(mem(900_000)?.nivel).toBe('normal')
  expect(mem(900_000)?.pct).toBeUndefined()
})

test('limiteCompactacion: rawMaxTokens, luego window, luego nada', async () => {
  expect(limiteCompactacion({ window: 1_000_000, breakdown: { rawMaxTokens: 400_000 } })).toBe(400_000)
  expect(limiteCompactacion({ window: 1_000_000 })).toBe(1_000_000)
  expect(limiteCompactacion({ breakdown: { rawMaxTokens: 0 }, window: 200_000 })).toBe(200_000)
  expect(limiteCompactacion({})).toBeUndefined()
  expect(limiteCompactacion(undefined)).toBeUndefined()
  expect(limiteCompactacion({ breakdown: { rawMaxTokens: Infinity }, window: 200_000 })).toBe(200_000)
  expect(limiteCompactacion({ window: Infinity })).toBeUndefined()
})

test('pedirUso/terminarUso: sin solapar y una sola repetición', async () => {
  const a = pedirUso(CTL_USO_INICIAL)
  expect(a.lanzar).toBe(true)
  const b = pedirUso(a.ctl)
  expect(b.lanzar).toBe(false)
  const c = pedirUso(b.ctl)
  expect(c.lanzar).toBe(false)
  const d = terminarUso(c.ctl)
  expect(d.lanzar).toBe(true)
  const e = terminarUso(d.ctl)
  expect(e.lanzar).toBe(false)
  expect(e.ctl).toEqual(CTL_USO_INICIAL)
})

test('AUDIT_CTX_*: válidos, inválidos y amarillo >= rojo', async () => {
  expect(U0).toEqual({ avisoPct: 80, cambioPct: 90 })
  expect(umbralesCtx({ avisoPct: '30', cambioPct: '60' })).toEqual({ avisoPct: 30, cambioPct: 60 })
  expect(umbralesCtx({ avisoPct: '-5', cambioPct: '150' })).toEqual(U0)
  expect(umbralesCtx({ avisoPct: '0', cambioPct: '1000' })).toEqual(U0)
  expect(umbralesCtx({ avisoPct: '1.5', cambioPct: 'abc' })).toEqual(U0)
  const u = umbralesCtx({ avisoPct: '50', cambioPct: '75' })
  expect(umbralesEnTokens(u, 400_000)).toEqual({ aviso: 200_000, cambio: 300_000 })
  // amarillo >= rojo: vuelve a los de defecto
  expect(umbralesEnTokens(umbralesCtx({ avisoPct: '95', cambioPct: '85' }), 400_000)).toEqual({ aviso: 320_000, cambio: 360_000 })
  expect(mem(300_000, 400_000, u)?.nivel).toBe('cambio')
})

test('terminal: la línea corta añade chat largo / cambia de chat', async () => {
  const l = (t: number) => lineaResumen({ ...BASE, tokens: t, ventana: 400_000 }, 0)
  expect(l(185_000)).toBe('Memoria 185k/400k')
  expect(l(330_000)).toBe('Memoria 330k/400k · ⚠ chat largo')
  expect(l(380_000)).toBe('Memoria 380k/400k · cambia de chat')
  expect(lineaResumen({ ...BASE, tokens: 100_000 }, 0)).toBe('Memoria 100k')
})

test('agentes de plugin con espacio de nombres: marcan el paso y se etiquetan sin prefijo', async () => {
  expect(pasoDeHerramienta({ tool: 'Agent', subagent_type: 'agent-director:tester' })).toBe('tester')
  expect(pasoDeHerramienta({ tool: 'Agent', subagent_type: 'agent-director:reviewer' })).toBe('reviewer')
  expect(pasoDeHerramienta({ tool: 'Agent', subagent_type: 'agent-director:Explore' })).toBe('Explore')
  expect(pasoDeHerramienta({ tool: 'Agent', subagent_type: 'otro:general-purpose' })).toBeUndefined()
  expect(etiquetaHerramienta({ tool: 'Agent', subagent_type: 'agent-director:implementer', description: 'panel' })).toBe('implementer · panel')
})

test('valorAjuste: userConfig primero, luego la variable de entorno, si no nada', () => {
  expect(valorAjuste('AUDIT_CACHE_MIN', { audit_cache_min: 5 }, { AUDIT_CACHE_MIN: '99' })).toBe('5')
  expect(valorAjuste('AUDIT_CTX_AVISO', { audit_ctx_aviso: '70' }, undefined)).toBe('70')
  expect(valorAjuste('AUDIT_CACHE_MIN', {}, { AUDIT_CACHE_MIN: '30' })).toBe('30')
  expect(valorAjuste('AUDIT_CTX_CAMBIO', undefined, {})).toBeUndefined()
  expect(valorAjuste('OTRA', { audit_cache_min: 5 }, undefined)).toBeUndefined()
})

test('valorAjuste alimenta minutosCache y umbralesCtx', () => {
  expect(minutosCache(valorAjuste('AUDIT_CACHE_MIN', { audit_cache_min: 5 }, undefined))).toBe(5)
  const u = umbralesCtx({
    avisoPct: valorAjuste('AUDIT_CTX_AVISO', { audit_ctx_aviso: 70 }, undefined),
    cambioPct: valorAjuste('AUDIT_CTX_CAMBIO', { audit_ctx_cambio: 85 }, undefined),
  })
  expect(u).toEqual({ avisoPct: 70, cambioPct: 85 })
})

test('ruta del límite: env, junto al registro y respaldo', async () => {
  const R = '.claude/auditoria/limite.json'
  expect(rutaLimite({ AUDIT_LIMITE: 'X/l.json', USERPROFILE: 'C:/u' }, R)).toBe('X/l.json')
  expect(rutaLimite({ AUDIT_REGISTRO: 'X/r.jsonl', USERPROFILE: 'C:/u' }, R)).toBe('C:/u/.claude/auditoria/limite.json')
  expect(rutaLimite({ CLAUDE_CONFIG_DIR: 'D:/cfg/' }, R)).toBe('D:/cfg/auditoria/limite.json')
  expect(rutaLimite({ HOME: '/home/a' }, R)).toBe('/home/a/.claude/auditoria/limite.json')
  expect(rutaLimite(undefined, R)).toBe(R)
})

test('reinicio de 5 h: resetsAt válido o null', async () => {
  const iso = '2026-12-05T18:00:00.000Z'
  expect(reinicioCincoHoras([{ kind: 'seven_day', percentUsed: 1, resetsAt: 'x' }, { kind: 'five_hour', percentUsed: 5, resetsAt: iso }])).toBe(iso)
  expect(reinicioCincoHoras([{ kind: 'five_hour', percentUsed: 5 }])).toBe(null)
  expect(reinicioCincoHoras([{ kind: 'five_hour', percentUsed: 5, resetsAt: 'no-fecha' }])).toBe(null)
  expect(reinicioCincoHoras(undefined)).toBe(null)
})

test('escribir límite: primera vez, cambio y refresco de 5 min', async () => {
  const base = { pct: 50, reinicio: 'A', ts: 1_000_000 }
  expect(debeEscribirLimite(undefined, base)).toBe(true)
  expect(debeEscribirLimite(base, { ...base, ts: base.ts + 1000 })).toBe(false)
  expect(debeEscribirLimite(base, { ...base, pct: 51, ts: base.ts + 1000 })).toBe(true)
  expect(debeEscribirLimite(base, { ...base, reinicio: 'B', ts: base.ts + 1000 })).toBe(true)
  expect(debeEscribirLimite(base, { ...base, ts: base.ts + 5 * 60_000 })).toBe(true)
})

test('idioma: la opción manda; sin ella, el idioma del sistema (es -> es, otro -> en)', async () => {
  expect(resolverIdioma('en', 'es-ES')).toBe('en')
  expect(resolverIdioma('es', 'en-US')).toBe('es')
  expect(resolverIdioma(' EN ', undefined)).toBe('en')
  expect(resolverIdioma(undefined, 'es-MX')).toBe('es')
  expect(resolverIdioma('', 'fr-FR')).toBe('en')
  expect(resolverIdioma('auto', 'es')).toBe('es')
  expect(resolverIdioma('xx', 'de')).toBe('en')
  expect(resolverIdioma(undefined, undefined)).toBe('en')
})

test('idioma en: textos del panel en inglés (y de vuelta a español)', async () => {
  const v = { ...BASE, tokens: 81_000, ventana: 100_000, ultimoMs: 67_000, ultimoFin: Date.parse('2026-12-05T13:05:00'), cacheFin: 1_000_000 + 47 * MIN }
  fijarIdioma('en')
  try {
    expect(armarLineas(BASE, 0)[0]?.texto).toBe('⚪ Idle')
    expect(armarLineas({ ...BASE, trabajando: true, turnoInicio: 1000 }, 66_000)[0]?.texto).toBe('● Working · 1:05')
    expect(datosCabecera(BASE, 0).estado).toBe('Idle')
    expect(datosCabecera(v, 1_000_000).ultimo).toBe('Last reply: 1:05 PM')
    expect(datosCabecera(v, 1_000_000).tardo).toBe('took 1 min 7 s')
    expect(datosCache(v, 1_000_000)?.texto).toBe('Cache: 47 min')
    expect(datosCache(v, 1_000_000 + 48 * MIN)?.texto).toBe('Cache expired')
    expect(datosMemoria(v)).toMatchObject({ titulo: 'Chat memory', texto: '81k of 100k · 81%' })
    expect(datosMemoria(v)?.aviso).toBe('⚠ Long chat: when this task is done, save progress and open a new one')
    expect(lineaResumen(v, 1_000_000)).toContain('Memory 81k/100k · ⚠ long chat · Cache 47 min')
    expect(etiquetaHerramienta({ tool: 'Read', file_path: 'D:/x/a.ts' })).toBe('Read a.ts')
    expect(etiquetaHerramienta({ tool: 'Bash' })).toBe('Run command')
    expect(etiquetaHerramienta({ tool: 'Grep', pattern: 'foo' })).toBe('Search foo')
    expect(tx('flujo')).toBe('Flow')
    expect(tx('noExiste')).toBe('noExiste')
    const f = { ...BASE, entradas: [{ ts: '', estado: 'terminado', pasos: [{ paso: 'tester', estado: 'falta', motivo: '' }], avisado: true, bloqueos: ['x'] }] }
    expect(avisoLineas(f)).toEqual(['✗ Missing tester · leader notified', '⚠ 1 action(s) blocked by hooks'])
  } finally {
    fijarIdioma('es')
  }
  expect(armarLineas(BASE, 0)[0]?.texto).toBe('⚪ En espera')
  expect(avisoLineas({ ...BASE, entradas: [{ ts: '', estado: 'terminado', pasos: [{ paso: 'tester', estado: 'falta', motivo: '' }], avisado: false, bloqueos: [] }] })).toEqual(['✗ Falta tester · sin avisar'])
})

const PANE_TERMINAL = { ...PANE, surface: 'terminal' } as const
// El kit corre con temporizadores; el tipo no viene declarado.
declare const setTimeout: (f: (v?: unknown) => void, ms: number) => unknown
const pausa = () => new Promise(r => setTimeout(r, 50))

test('límite: los pasos de un subagente refrescan limite.json sin renovar la caché ni repetirse en 30 s', async ($, on) => {
  const escritos: string[] = []
  let consultas = 0
  on('fs.write', (_, e: any) => {
    escritos.push(String(e.path))

    return { value: undefined }
  })
  on('session.usage', () => {
    consultas += 1

    return { value: { context: { tokens: 1000 }, rateLimits: [{ kind: 'five_hour', percentUsed: 90 + consultas }] } } as any
  })
  on('turn.step', async function* () {
    return { answer: '', toolUses: [] } as any
  })
  const paso = async () => {
    for await (const _ of ($ as any).turn.step({ agentId: 'a1', model: 'm', turnIndex: 0, stepIndex: 0, messages: [] })) {
      // sin fragmentos
    }
    await pausa()
  }
  await paso()
  await paso()
  expect(escritos).toHaveLength(1)
  expect(escritos[0]).toContain('limite.json')
  expect(consultas).toBe(1)
  const ui = await $.ui.mount(PANE_TERMINAL)
  expect(await ui.find({ type: 'Text', text: /Caché|Cache/ })).toBeFalsy()
  await ui.unmount()
})

// Lanza llamadas de herramienta (command 'falla' = isError, 'bloqueada' = deny) y devuelve la fila commit.
async function filaCommit($: any, on: any, llamadas: Array<Record<string, unknown>>): Promise<string | undefined> {
  on('tool.call', (_: unknown, e: any) => {
    if (String(e.command).includes('bloqueada')) return { deny: 'no' }

    return { result: 'r', text: 't', isError: String(e.command).includes('falla') }
  })
  for (const [i, l] of llamadas.entries()) {
    await $.tool.call({ ...l, tool_use_id: `c${i}` })
    await pausa()
  }
  const ui = await $.ui.mount(PANE_TERMINAL)
  const fila = await ui.find({ type: 'Text', text: /^. commit/ })
  await ui.unmount()

  return fila?.text
}

const COMMIT = { tool: 'Bash', command: 'git commit -m x' }

test('commit correcto queda ✓', async ($, on) => {
  expect(await filaCommit($, on, [COMMIT])).toContain('✓ commit')
})

test('commit fallido no queda ✓', async ($, on) => {
  expect(await filaCommit($, on, [{ tool: 'Bash', command: 'git commit -m falla' }])).toBe('○ commit')
})

test('commit bloqueado no queda ✓', async ($, on) => {
  expect(await filaCommit($, on, [{ tool: 'PowerShell', command: 'git commit -m bloqueada' }])).toBe('○ commit')
})

test('una edición posterior invalida el ✓ de commit', async ($, on) => {
  expect(await filaCommit($, on, [COMMIT, { tool: 'Edit', file_path: 'a.ts' }])).toBe('○ commit')
})

test('commit: con dato del auditor de ese turno manda el auditor', async () => {
  const con = (estado: string) => ({ ...BASE, flujo: [{ paso: 'commit', seg: 1 }], entradas: [{ ...ENT, pasos: [pasoR('commit', estado)] }] })
  expect(filasFlujo(con('falta'))[4]).toMatchObject({ estado: 'falta' })
  expect(filasFlujo(con('na'))[4]).toMatchObject({ estado: 'na' })
  expect(filasFlujo(con('ok'))[4]).toMatchObject({ estado: 'ok', seg: 1 })
  expect(filasFlujo({ ...con('falta'), trabajando: true })[4]).toMatchObject({ estado: 'ok' })
})

test('turno automático: solo por el inicio del texto, no por citarlo', async () => {
  expect(esTurnoAutomatico('¿por qué sale "Stop hook feedback"?')).toBe(false)
  expect(esTurnoAutomatico('el log trae <task-notification> y no sé qué es')).toBe(false)
  expect(esTurnoAutomatico('<system-reminder>a\nb</system-reminder>\n<system-reminder>c</system-reminder>\n<task-notification>x')).toBe(true)
  expect(esTurnoAutomatico('<system-reminder>x</system-reminder>\narregla el panel')).toBe(false)
  expect(esTurnoAutomatico('Stop hook feedback:\nalgo')).toBe(true)
  expect(esTurnoAutomatico('Auditor: falta tester.')).toBe(true)
})

test('informe de un agente con prefijo de plugin cierra la actividad por tipo', async () => {
  const v = marcarAsync(iniciarHerramienta(BASE, { id: 'a', etiqueta: 'tester · probar', inicio: 0, agente: true }), 'a')
  expect(idAsyncDeInforme(v, undefined, 'agent-director:tester')).toBe('a')
})

test('agente síncrono cuyo informe cita "Async agent launched" no queda en curso', async () => {
  const cita = 'El informe dice "Async agent launched" en el log'
  expect(esLanzamientoAsync({ result: { status: 'completed', content: cita }, text: cita })).toBe(false)
  expect(esLanzamientoAsync({ text: cita })).toBe(false)
  expect(esLanzamientoAsync({ result: { status: 'completed' }, text: 'Async agent launched' })).toBe(false)
})

test('límite de 5 h: el rojo respeta audit_limite_pausa (0 = 90)', async () => {
  expect(colorLimite(75, 70)).toBe('red')
  expect(colorAnillo(75, 70)).toBe('#f85149')
  expect(colorLimite(92, 95)).toBe('yellow')
  expect([undefined, '0', 'x', '70'].map(r => umbralRojo(r))).toEqual([90, 90, 90, 70])
  expect(valorAjuste('AUDIT_LIMITE_PAUSA', { audit_limite_pausa: 70 }, undefined)).toBe('70')
})
