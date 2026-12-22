import { atom, read, update } from 'claude-code'
import type { PluginOptions, Register } from 'claude-code'

import type { Activo, Entrada, Hecho, Paso, Vista } from '../types'

// ---- Idioma de los textos del panel (es | en) ----

export type Idioma = 'es' | 'en'

const TEXTOS: Record<Idioma, Record<string, string>> = {
  es: {
    avisoAmarillo: '⚠ Chat largo: al terminar esta tarea, guarda el progreso y abre uno nuevo',
    avisoRojo: '→ Cambia de chat ya: escribe /agent-director:guardar-progreso y luego "continúa" en uno nuevo',
    am: ' a. m.',
    pm: ' p. m.',
    cacheCaducada: 'Caché caducada',
    cacheTodo: 'todo el contexto',
    cacheTokens: 'los {0}',
    cacheDetalle: 'El próximo mensaje relee {0} completos',
    cacheMin: 'Caché: {0} min',
    cacheAviso: 'La caché caduca en 5 min',
    memoriaTitulo: 'Memoria del chat',
    memoriaDe: '{0} de {1} · {2}%',
    memoriaAlt: 'Memoria al {0}%',
    resumenUlt: 'Últ. {0} ({1})',
    resumenMemoria: 'Memoria {0}',
    resumenCambia: '{0} · cambia de chat',
    resumenLargo: '{0} · ⚠ chat largo',
    leer: 'Leer',
    editar: 'Editar',
    escribir: 'Escribir',
    ejecutar: 'Ejecutar comando',
    buscar: 'Buscar',
    comandoDesc: 'Abre el panel de auditoría de la sesión',
    panelTitulo: 'Auditoría',
    panelAbierto: 'Panel de auditoría abierto.',
    trabajando: 'Trabajando',
    agentesCurso: 'Agentes en curso',
    enEspera: 'En espera',
    ultimaRespuesta: 'Última respuesta: {0}',
    tardo: 'tardó {0}',
    limAlt: 'límite de 5 horas al {0}%',
    limAltSin: 'límite de 5 horas sin dato',
    limite5h: 'Límite 5 h',
    consumo: 'Consumo',
    flujo: 'Flujo',
    actividad: 'Actividad',
    falta: '✗ Falta {0} · {1}',
    avisadoLider: 'avisado al líder',
    sinAvisar: 'sin avisar',
    bloqueadas: '⚠ {0} acción(es) bloqueada(s) por hooks',
  },
  en: {
    avisoAmarillo: '⚠ Long chat: when this task is done, save progress and open a new one',
    avisoRojo: '→ Switch chats now: type /agent-director:guardar-progreso and then "continue" in a new one',
    am: ' AM',
    pm: ' PM',
    cacheCaducada: 'Cache expired',
    cacheTodo: 'the whole context',
    cacheTokens: 'the {0} tokens',
    cacheDetalle: 'The next message re-reads {0} in full',
    cacheMin: 'Cache: {0} min',
    cacheAviso: 'The cache expires in 5 min',
    memoriaTitulo: 'Chat memory',
    memoriaDe: '{0} of {1} · {2}%',
    memoriaAlt: 'Memory at {0}%',
    resumenUlt: 'Last {0} ({1})',
    resumenMemoria: 'Memory {0}',
    resumenCambia: '{0} · switch chat',
    resumenLargo: '{0} · ⚠ long chat',
    leer: 'Read',
    editar: 'Edit',
    escribir: 'Write',
    ejecutar: 'Run command',
    buscar: 'Search',
    comandoDesc: 'Opens the session audit panel',
    panelTitulo: 'Audit',
    panelAbierto: 'Audit panel opened.',
    trabajando: 'Working',
    agentesCurso: 'Agents running',
    enEspera: 'Idle',
    ultimaRespuesta: 'Last reply: {0}',
    tardo: 'took {0}',
    limAlt: '5-hour limit at {0}%',
    limAltSin: '5-hour limit unknown',
    limite5h: '5 h limit',
    consumo: 'Usage',
    flujo: 'Flow',
    actividad: 'Activity',
    falta: '✗ Missing {0} · {1}',
    avisadoLider: 'leader notified',
    sinAvisar: 'not notified',
    bloqueadas: '⚠ {0} action(s) blocked by hooks',
  },
}

let idioma: Idioma = 'es'

// Cambia el idioma de los textos (register lo fija al arrancar; las pruebas lo usan directamente).
export function fijarIdioma(i: Idioma): void {
  idioma = i
}

// Lógica pura: audit_idioma (userConfig) o AUDIT_IDIOMA si es "es"/"en"; si no, el idioma del sistema
// (empieza por "es" -> es; cualquier otro -> en).
export function resolverIdioma(opcion: string | undefined, local: string | undefined): Idioma {
  const o = (opcion ?? '').trim().toLowerCase()
  if (o.startsWith('es')) return 'es'
  if (o.startsWith('en')) return 'en'

  return (local ?? '').trim().toLowerCase().startsWith('es') ? 'es' : 'en'
}

// Idioma de la interfaz según el navegador o, si no hay, según Intl.
function idiomaLocal(): string | undefined {
  const nav = (globalThis as { navigator?: { language?: string } }).navigator?.language
  if (nav) return nav
  try {
    return Intl.DateTimeFormat().resolvedOptions().locale
  } catch {
    return undefined
  }
}

// Texto del idioma actual con {0}, {1}... sustituidos (si falta la clave, el español).
export function tx(clave: string, ...vals: Array<string | number>): string {
  const base = TEXTOS[idioma][clave] ?? TEXTOS.es[clave] ?? clave

  return vals.reduce<string>((s, v, i) => s.split(`{${i}}`).join(String(v)), base)
}

const PANEL = 'auditoria'
// Último recurso (sin variables de entorno): ruta relativa, no fija a una PC
const REGISTRO_RESPALDO = '.claude/auditoria/registro.jsonl'
type EntornoRuta = { AUDIT_REGISTRO?: string; CLAUDE_CONFIG_DIR?: string; USERPROFILE?: string; HOME?: string }

// Ruta del registro: AUDIT_REGISTRO, luego CLAUDE_CONFIG_DIR/auditoria, luego home/.claude/auditoria, luego `respaldo`.
export function rutaRegistro(env: EntornoRuta | undefined, respaldo: string): string {
  if (env?.AUDIT_REGISTRO) return env.AUDIT_REGISTRO
  if (env?.CLAUDE_CONFIG_DIR) return `${env.CLAUDE_CONFIG_DIR.replace(/[\\/]+$/, '')}/auditoria/registro.jsonl`
  const home = env?.USERPROFILE || env?.HOME

  return home ? `${home.replace(/[\\/]+$/, '')}/.claude/auditoria/registro.jsonl` : respaldo
}

// Archivo de estado del límite de 5 h (lo lee el hook limite.ps1): AUDIT_LIMITE, o junto al registro.
export function rutaLimite(env: (EntornoRuta & { AUDIT_LIMITE?: string }) | undefined, respaldo: string): string {
  if (env?.AUDIT_LIMITE) return env.AUDIT_LIMITE

  return rutaRegistro({ ...env, AUDIT_REGISTRO: undefined }, respaldo).replace(/registro\.jsonl$/, 'limite.json')
}

const REGISTRO = rutaRegistro(
  (globalThis as { process?: { env?: EntornoRuta } }).process?.env,
  REGISTRO_RESPALDO,
)
const LIMITE_RESPALDO = '.claude/auditoria/limite.json'
const LIMITE_ARCHIVO = rutaLimite(
  (globalThis as { process?: { env?: EntornoRuta } }).process?.env,
  LIMITE_RESPALDO,
)
const REFRESCO_LIMITE_MS = 5 * 60 * 1000
// Con pasos de subagentes, el uso se consulta como mucho una vez en este tiempo.
const REFRESCO_SUBAGENTE_MS = 30 * 1000
const PAUSA_DEFECTO = 90
const MAX_LECTURA = 1024 * 1024
const MAX_HECHOS = 8
const MAX_ACTIVIDAD = 3
const MAX_ETIQUETA = 26
const CADUCIDAD_MS = 30 * 60 * 1000
const CADUCIDAD_ASYNC_MS = 3 * 60 * 60 * 1000
const VACIO: Vista = {
  entradas: [],
  trabajando: false,
  turnoInicio: 0,
  ultimoInicio: 0,
  ultimoMs: 0,
  activos: [],
  hechos: [],
  flujo: [],
  tokens: 0,
  limite5h: -1,
  tick: 0,
}

const vista = atom({ plugin: 'agent-director', key: 'vista' } as const, VACIO, {
  shape: 'vista-7',
})

// Última lectura del archivo: si no cambia, no se redibuja.
let ultimoClave: string | undefined
// Timer de refresco: se cancela antes de crear otro (session.start puede repetirse).
let timer: { cancel: () => void } | undefined
// Reloj de 1 s: solo vive mientras hay algo en curso.
let reloj: { cancel: () => void } | undefined
// Reloj lento (30 s) de la cuenta atrás de la caché: se para al caducar.
let relojCache: { cancel: () => void } | undefined
// agentId (del motor) -> tool_use_id de la llamada Agent que lo lanzó.
const herramientaDeAgente = new Map<string, string>()

const texto = (v: unknown): string => (typeof v === 'string' ? v : '')
const lista = (v: unknown): unknown[] => (Array.isArray(v) ? v : [])
const textos = (v: unknown): string[] =>
  lista(v).filter((x): x is string => typeof x === 'string')

function aPaso(r: Record<string, unknown>): Paso {
  return { paso: texto(r.paso), estado: texto(r.estado), motivo: texto(r.motivo) }
}

function aEntrada(o: Record<string, unknown>): Entrada {
  return {
    ts: texto(o.ts),
    estado: texto(o.estado),
    pasos: lista(o.pasos)
      .filter(a => a !== null && typeof a === 'object')
      .map(a => aPaso(a as Record<string, unknown>)),
    avisado: o.avisado === true,
    bloqueos: textos(o.bloqueos),
  }
}

// Lógica pura: líneas JSONL -> entradas de una sesión (ignora líneas rotas).
export function entradasDeSesion(raw: string, sesion: string): Entrada[] {
  const salida: Entrada[] = []
  for (const linea of raw.split('\n')) {
    if (linea.trim() === '') continue
    try {
      const o = JSON.parse(linea) as Record<string, unknown>
      if (o !== null && typeof o === 'object' && o.session_id === sesion) {
        salida.push(aEntrada(o))
      }
    } catch {
      // línea rota: se ignora
    }
  }
  // Los turnos sin trabajo (preguntas, comandos) no tapan la última auditoría real.
  const conTrabajo = salida.filter(e => e.estado !== 'sin_trabajo')
  return (conTrabajo.length > 0 ? conTrabajo : salida).slice(-30)
}

const recorta = (s: string, n: number): string =>
  s.length > n ? `${s.slice(0, n - 1)}…` : s

// ---- Lógica pura del estado en vivo (reductores) ----

const seg = (ms: number): number => Math.max(0, Math.floor(ms / 1000))

export function mmss(ms: number): string {
  const t = seg(ms)
  return `${Math.floor(t / 60)}:${String(t % 60).padStart(2, '0')}`
}

// Mensajes que no escribe el usuario (lista de auditoria.ps1, más [SYSTEM NOTIFICATION).
const MARCAS_AUTOMATICAS = [
  'Another Claude session sent a message',
  '<task-notification',
  '<agent-message',
  '<side-sessions-event',
  '<ci-monitor-event',
  '[SYSTEM NOTIFICATION',
  'Stop hook feedback',
  'Auditor:',
]

export function esTurnoAutomatico(text: string): boolean {
  // Cuenta el inicio del texto (sin los system-reminder): citar una marca no lo vuelve automático.
  const t = (text ?? '').replace(/^\s*(<system-reminder>[\s\S]*?<\/system-reminder>\s*)+/, '').trim()

  return t === '' || MARCAS_AUTOMATICAS.some(m => t.startsWith(m))
}

export function iniciarTurno(v: Vista, ms: number, automatico = false): Vista {
  // Turno automático: el flujo, la actividad y los previos se conservan.
  if (automatico) return { ...v, trabajando: true, turnoInicio: ms }
  // Lo que agentes async terminaron fuera de turno se hereda; la Actividad conserva las últimas 3 anteriores.
  const previos = v.hechos.length > 0 ? v.hechos.slice(0, MAX_ACTIVIDAD) : (v.previos ?? [])

  return {
    ...v,
    trabajando: true,
    turnoInicio: ms,
    ultimoInicio: ms,
    hechos: v.herencia?.hechos ?? [],
    flujo: v.herencia?.flujo ?? [],
    herencia: undefined,
    previos,
  }
}

export function terminarTurno(v: Vista, ms: number = Date.now()): Vista {
  const ultimoMs = v.turnoInicio > 0 ? Math.max(0, ms - v.turnoInicio) : v.ultimoMs
  // Los agentes en segundo plano sobreviven al fin del turno.
  const ultimoFin = v.turnoInicio > 0 ? ms : v.ultimoFin
  return { ...v, trabajando: false, turnoInicio: 0, ultimoMs, ultimoFin, activos: v.activos.filter(a => a.asincrono) }
}

// ---- Formato de hora/duración y caché (lógica pura) ----

const MIN_CACHE_DEFECTO = 60
const AVISO_CACHE_MS = 5 * 60 * 1000
const VERDE_CACHE_MS = 10 * 60 * 1000
const TIC_CACHE_MS = 30 * 1000

// Hora local en 12 h: "1:05 p. m." (es) o "1:05 PM" (en).
export function horaLocal(ms: number): string {
  const d = new Date(ms)
  const h = d.getHours()
  const h12 = h % 12 === 0 ? 12 : h % 12

  return `${h12}:${String(d.getMinutes()).padStart(2, '0')}${tx(h < 12 ? 'am' : 'pm')}`
}

// Duración legible: "12 s", "1 min 5 s", "2 min".
export function duracionLarga(ms: number): string {
  const t = seg(ms)
  if (t < 60) return `${t} s`
  const s = t % 60

  return s === 0 ? `${Math.floor(t / 60)} min` : `${Math.floor(t / 60)} min ${s} s`
}

// Minutos de vida de la caché: AUDIT_CACHE_MIN si es un número positivo; si no, 60.
export function minutosCache(raw: string | undefined): number {
  const n = Number(raw)

  return raw !== undefined && raw.trim() !== '' && Number.isFinite(n) && n > 0 ? n : MIN_CACHE_DEFECTO
}

const minutosConfigurados = (): number => minutosCache(ajuste('AUDIT_CACHE_MIN'))

export function renovarCache(v: Vista, ms: number, minutos: number): Vista {
  return { ...v, cacheFin: ms + minutos * 60_000, cacheAviso: false }
}

export type DatosCache = { texto: string; detalle: string; color: 'success' | 'warning' | 'error'; caducada: boolean }

const kilos = (n: number): string =>
  n >= 1_000_000 ? `${+(n / 1_000_000).toFixed(1)}M` : `${Math.round(n / 1000)}k`

// Cuenta atrás de la caché; undefined si no hay que mostrarla (turno abierto o sin datos).
export function datosCache(v: Vista, ms: number): DatosCache | undefined {
  if (v.trabajando || !v.cacheFin || v.cacheFin <= 0) return undefined
  const resto = v.cacheFin - ms
  if (resto <= 0) {
    const que = v.tokens > 0 ? tx('cacheTokens', kilos(v.tokens)) : tx('cacheTodo')

    return { texto: tx('cacheCaducada'), detalle: tx('cacheDetalle', que), color: 'error', caducada: true }
  }

  return {
    texto: tx('cacheMin', Math.ceil(resto / 60_000)),
    detalle: '',
    color: resto >= VERDE_CACHE_MS ? 'success' : 'warning',
    caducada: false,
  }
}

// ¿Toca el aviso de 5 min (una vez por periodo)?
// Con una caché total de 5 min o menos no se avisa (el aviso saldría nada más renovar).
export function debeAvisarCache(v: Vista, ms: number, minutosTotales: number = MIN_CACHE_DEFECTO): boolean {
  if (v.trabajando || !v.cacheFin || v.cacheAviso || minutosTotales * 60_000 <= AVISO_CACHE_MS) return false
  const resto = v.cacheFin - ms

  return resto > 0 && resto <= AVISO_CACHE_MS
}

// El reloj de caché solo se cancela fuera de turno y con la caché ya caducada o ausente.
export function debeCancelarRelojCache(v: Vista, ms: number): boolean {
  if (v.trabajando) return false

  return !v.cacheFin || ms >= v.cacheFin
}

// Al abrir la sesión: caché futura = rearmar reloj; ya pasada = limpiarla (sin "caducada").
export function cacheAlAbrir(v: Vista, ms: number): { vista: Vista; rearmar: boolean } {
  if (!v.cacheFin) return { vista: v, rearmar: false }
  if (v.cacheFin > ms) return { vista: v, rearmar: true }

  return { vista: { ...v, cacheFin: undefined, cacheAviso: false }, rearmar: false }
}

export type NivelMemoria = 'normal' | 'aviso' | 'cambio'
export type DatosMemoria = {
  titulo: string
  texto: string
  pct?: number
  nivel?: NivelMemoria
  color?: string
  aviso?: string
}
export type UmbralesCtx = { avisoPct: number; cambioPct: number }
export type EnvCtx = { avisoPct?: string; cambioPct?: string }

export const CTX_AVISO_DEFECTO = 80
export const CTX_CAMBIO_DEFECTO = 90

const entero = (raw: string | undefined, digitos: RegExp, min: number, max: number): number | undefined => {
  if (raw === undefined || !digitos.test(raw)) return undefined
  const n = Number(raw)

  return n >= min && n <= max ? n : undefined
}

// Umbrales: % del límite de compactación (1–100); valor malo = el de defecto.
export function umbralesCtx(e: EnvCtx): UmbralesCtx {
  return {
    avisoPct: entero(e.avisoPct, /^\d{1,3}$/, 1, 100) ?? CTX_AVISO_DEFECTO,
    cambioPct: entero(e.cambioPct, /^\d{1,3}$/, 1, 100) ?? CTX_CAMBIO_DEFECTO,
  }
}

const envProceso = (): Record<string, string | undefined> | undefined =>
  (globalThis as { process?: { env?: Record<string, string | undefined> } }).process?.env

// Claves de userConfig (plugin.json) y su variable de entorno de respaldo.
const CLAVES_AJUSTE: Record<string, string> = {
  AUDIT_CACHE_MIN: 'audit_cache_min',
  AUDIT_CTX_AVISO: 'audit_ctx_aviso',
  AUDIT_CTX_CAMBIO: 'audit_ctx_cambio',
  AUDIT_IDIOMA: 'audit_idioma',
  AUDIT_LIMITE_PAUSA: 'audit_limite_pausa',
}

// Lógica pura: valor de un ajuste como texto. Primero el userConfig (`options` de register);
// si falta, la variable de entorno si existe; si no, undefined (rige el valor por defecto).
export function valorAjuste(
  nombre: string,
  opciones: PluginOptions | undefined,
  env: Record<string, string | undefined> | undefined,
): string | undefined {
  const v = opciones?.[CLAVES_AJUSTE[nombre] ?? '']
  if (typeof v === 'number' || (typeof v === 'string' && v.trim() !== '')) return String(v)

  return env?.[nombre]
}

// Opciones del plugin tal como las entregó el motor a register (se renuevan al recargar el módulo).
let opcionesPlugin: PluginOptions | undefined
const ajuste = (nombre: string): string | undefined => valorAjuste(nombre, opcionesPlugin, envProceso())

const umbralesConfigurados = (): UmbralesCtx =>
  umbralesCtx({
    avisoPct: ajuste('AUDIT_CTX_AVISO'),
    cambioPct: ajuste('AUDIT_CTX_CAMBIO'),
  })

const enTokens = (pct: number, limite: number): number => (limite > 0 ? (pct / 100) * limite : Infinity)

// Tokens a partir de los cuales hay aviso / cambio: % del límite (sin límite no hay aviso).
// Si el amarillo no queda por debajo del rojo, se usan los de defecto.
export function umbralesEnTokens(u: UmbralesCtx, limite: number): { aviso: number; cambio: number } {
  const aviso = enTokens(u.avisoPct, limite)
  const cambio = enTokens(u.cambioPct, limite)
  if (u.avisoPct < u.cambioPct) return { aviso, cambio }

  return { aviso: enTokens(CTX_AVISO_DEFECTO, limite), cambio: enTokens(CTX_CAMBIO_DEFECTO, limite) }
}

export function nivelMemoria(tokens: number, u: UmbralesCtx, limite: number): NivelMemoria {
  const t = umbralesEnTokens(u, limite)
  if (tokens >= t.cambio) return 'cambio'

  return tokens >= t.aviso ? 'aviso' : 'normal'
}

const colorNivel = (n: NivelMemoria): string => (n === 'cambio' ? ROJO : n === 'aviso' ? AMARILLO : VERDE)

// Memoria del chat (v.ventana = límite de compactación): sin límite, sin avisos y sin barra.
export function datosMemoria(v: Vista, u: UmbralesCtx = umbralesConfigurados()): DatosMemoria | undefined {
  if (v.tokens <= 0) return undefined
  const w = v.ventana ?? 0
  const nivel = nivelMemoria(v.tokens, u, w)
  const aviso = nivel === 'cambio' ? tx('avisoRojo') : nivel === 'aviso' ? tx('avisoAmarillo') : undefined
  if (w <= 0) {
    return { titulo: tx('memoriaTitulo'), texto: kilos(v.tokens), nivel, color: nivel === 'normal' ? undefined : colorNivel(nivel), aviso }
  }
  const pct = Math.min(100, Math.round((v.tokens / w) * 100))

  return { titulo: tx('memoriaTitulo'), texto: tx('memoriaDe', kilos(v.tokens), kilos(w), pct), pct, nivel, color: colorNivel(nivel), aviso }
}

// Línea corta para terminal: "Últ. 1:05 p. m. (12 s) · Memoria 81k/400k · Caché 47 min" (en inglés: "Last ... · Memory ... · Cache ...").
export function lineaResumen(v: Vista, ms: number): string {
  const partes: string[] = []
  if (!v.trabajando && v.ultimoMs > 0 && v.ultimoFin) {
    partes.push(tx('resumenUlt', horaLocal(v.ultimoFin), duracionLarga(v.ultimoMs)))
  }
  const m = datosMemoria(v)
  if (m) {
    const base = tx('resumenMemoria', m.pct === undefined ? kilos(v.tokens) : `${kilos(v.tokens)}/${kilos(v.ventana ?? 0)}`)
    partes.push(m.nivel === 'cambio' ? tx('resumenCambia', base) : m.nivel === 'aviso' ? tx('resumenLargo', base) : base)
  }
  const c = datosCache(v, ms)
  if (c) partes.push(c.caducada ? c.texto : c.texto.replace(/^(\S+): /, '$1 '))

  return partes.join(' · ')
}

// ¿El resultado de next(e) de un Agent dice que quedó lanzado en segundo plano?
export function esLanzamientoAsync(r: unknown): boolean {
  if (r === null || typeof r !== 'object') return false
  const o = r as { text?: unknown; result?: unknown }
  // El campo de estado manda; sin él, solo vale el inicio del texto (un informe puede citar la frase).
  const estado = (o.result as { status?: unknown } | null | undefined)?.status
  if (typeof estado === 'string') return estado === 'async_launched'

  return /^\s*(Async agent launched|async_launched)/i.test(texto(o.text) || texto(o.result))
}

export function marcarAsync(v: Vista, id: string): Vista {
  return { ...v, activos: v.activos.map(a => (a.id === id ? { ...a, asincrono: true } : a)) }
}

// Id de la actividad async a cerrar por un informe de fin (por agente conocido o, si no, por tipo).
export function idAsyncDeInforme(v: Vista, idHerramienta: string | undefined, tipo: string): string | undefined {
  const asyncs = v.activos.filter(a => a.asincrono)
  const directo = asyncs.find(a => a.id === idHerramienta)
  if (directo) return directo.id
  const t = tipoAgente(tipo).toLowerCase()

  return asyncs.find(a => a.etiqueta.toLowerCase().startsWith(`${t} ·`))?.id
}

export function iniciarHerramienta(v: Vista, a: Activo): Vista {
  return { ...v, activos: [...v.activos.filter(x => x.id !== a.id), a].slice(-20) }
}

export function terminarHerramienta(v: Vista, id: string, ms: number, fallo = false): Vista {
  const activo = v.activos.find(x => x.id === id)
  if (!activo) return v
  // Un commit fallido o bloqueado no cuenta como paso hecho.
  const a = fallo && activo.paso === 'commit' ? { ...activo, paso: undefined } : activo
  const hecho: Hecho = { etiqueta: a.etiqueta, seg: seg(ms - a.inicio), agente: a.agente, sub: a.sub }
  const base = marcarPaso(v, a.paso, hecho.seg)
  const fuera = !v.trabajando && a.asincrono === true
  const hechos = [hecho, ...v.hechos].slice(0, MAX_HECHOS)
  const flujoPrev = v.herencia?.flujo ?? []
  const flujoHerencia = a.paso
    ? [...flujoPrev.filter(f => f.paso !== a.paso), { paso: a.paso, seg: hecho.seg }]
    : flujoPrev

  return {
    ...base,
    activos: v.activos.filter(x => x.id !== id),
    hechos,
    herencia: fuera
      ? { flujo: flujoHerencia, hechos: [hecho, ...(v.herencia?.hechos ?? [])].slice(0, MAX_HECHOS) }
      : v.herencia,
  }
}

// Anota un paso del flujo como hecho en este turno (sin paso, no cambia nada).
export function marcarPaso(v: Vista, paso: string | undefined, segs: number): Vista {
  if (!paso) return v

  return { ...v, flujo: [...v.flujo.filter(f => f.paso !== paso), { paso, seg: segs }] }
}

// Una edición posterior deja sin valor el commit ya marcado.
export function quitarPaso(v: Vista, paso: string): Vista {
  return { ...v, flujo: v.flujo.filter(f => f.paso !== paso) }
}

const EDICIONES = new Set(['Edit', 'Write', 'MultiEdit', 'NotebookEdit'])

// ¿El resultado de next(e) dice que la llamada falló o que un hook la bloqueó?
export function llamadaFallida(r: unknown): boolean {
  const o = r as { isError?: unknown; deny?: unknown } | null | undefined

  return o?.isError === true || o?.deny !== undefined
}

// Fin de una llamada: cierra la actividad y, si editó archivos, invalida el commit.
export function cerrarLlamada(v: Vista, id: string, nombre: string, fallo: boolean, ms: number): Vista {
  const fin = terminarHerramienta(v, id, ms, fallo)

  return !fallo && EDICIONES.has(nombre) ? quitarPaso(fin, 'commit') : fin
}

// Quita lo que lleva más de la caducidad en curso (por si un fin de herramienta se perdió).
export function purgarActivos(v: Vista, ms: number): Vista {
  const vivos = v.activos.filter(a => ms - a.inicio <= (a.asincrono ? CADUCIDAD_ASYNC_MS : CADUCIDAD_MS))
  return vivos.length === v.activos.length ? v : { ...v, activos: vivos }
}

export function conTick(v: Vista, ms: number): Vista {
  return { ...purgarActivos(v, ms), tick: v.tick + 1 }
}

export function conConsumo(v: Vista, tokens: number, limite5h: number, ventana?: number): Vista {
  return { ...v, tokens, limite5h, ventana: ventana && ventana > 0 ? ventana : undefined }
}

export function hayEnCurso(v: Vista): boolean {
  return v.trabajando || v.activos.length > 0
}

const nombreArchivo = (r: string): string => r.split(/[\\/]/).filter(Boolean).at(-1) ?? r

const INTERNAS = new Set(['SubagentHandback', 'ToolSearch', 'SendMessage', 'TaskStop'])

// Herramientas de plomería que no son trabajo real: no se muestran en la Actividad.
export function esInterna(nombre: string): boolean {
  return (
    INTERNAS.has(nombre) ||
    nombre.startsWith('mcp__ccd_') ||
    nombre === 'mcp__visualize__read_me'
  )
}

// mcp__servidor__herramienta -> herramienta
export const nombreCorto = (n: string): string => n.replace(/^mcp__.*?__/, '')

const esAgenteTool = (n: string): boolean => n === 'Agent' || n === 'Task'

export const esAgente = (e: Record<string, unknown>): boolean => esAgenteTool(texto(e.tool))

// ---- Pasos del flujo ----

export const PASOS = ['Explore', 'implementer', 'tester', 'reviewer', 'commit']

// Quita el espacio de nombres de plugin ("agent-director:tester" -> "tester").
export function tipoAgente(v: unknown): string {
  return texto(v).replace(/^[^:]+:/, '')
}

// Lógica pura: evento tool.call -> paso del flujo al que corresponde (si alguno).
export function pasoDeHerramienta(e: Record<string, unknown>): string | undefined {
  const nombre = texto(e.tool)
  if (esAgenteTool(nombre)) {
    const tipo = tipoAgente(e.subagent_type).toLowerCase()

    return PASOS.slice(0, 4).find(p => p.toLowerCase() === tipo)
  }
  if ((nombre === 'Bash' || nombre === 'PowerShell') && /\bgit\s+commit\b/.test(texto(e.command))) {
    return 'commit'
  }

  return undefined
}

const VERBOS: Record<string, string> = {
  Read: 'leer',
  Edit: 'editar',
  MultiEdit: 'editar',
  NotebookEdit: 'editar',
  Write: 'escribir',
}

function etiquetaArchivo(verbo: string, e: Record<string, unknown>): string {
  const ruta = texto(e.file_path) || texto(e.notebook_path) || texto(e.path)
  return ruta ? `${verbo} ${nombreArchivo(ruta)}` : verbo
}

function etiquetaGenerica(nombre: string, e: Record<string, unknown>): string {
  const d = texto(e.description) || texto(e.url) || texto(e.query) || texto(e.command)

  const corto = nombreCorto(nombre)

  return d ? `${corto} ${d.split('\n')[0] ?? ''}` : corto
}

// Lógica pura: evento tool.call -> etiqueta de una línea, máx. 26 caracteres (MAX_ETIQUETA).
export function etiquetaHerramienta(e: Record<string, unknown>): string {
  const nombre = texto(e.tool)
  let t: string
  if (esAgenteTool(nombre)) {
    t = `${tipoAgente(e.subagent_type) || 'general-purpose'} · ${texto(e.description)}`
  } else if (nombre === 'Bash') {
    t = texto(e.description) || tx('ejecutar')
  } else if (nombre === 'Grep' || nombre === 'Glob') {
    t = `${tx('buscar')} ${texto(e.pattern)}`.trim()
  } else if (VERBOS[nombre]) {
    t = etiquetaArchivo(tx(VERBOS[nombre] ?? nombre), e)
  } else {
    t = etiquetaGenerica(nombre, e)
  }

  return recorta(t, MAX_ETIQUETA)
}

export function limiteCincoHoras(limites: unknown): number {
  const f = lista(limites).find(
    l => l !== null && typeof l === 'object' && (l as { kind?: unknown }).kind === 'five_hour',
  ) as { percentUsed?: unknown } | undefined
  return typeof f?.percentUsed === 'number' ? f.percentUsed : -1
}

// Hora de reinicio (ISO) de la ventana de 5 h; null si no viene o no es una fecha válida.
export function reinicioCincoHoras(limites: unknown): string | null {
  const f = lista(limites).find(
    l => l !== null && typeof l === 'object' && (l as { kind?: unknown }).kind === 'five_hour',
  ) as { resetsAt?: unknown } | undefined
  const r = f?.resetsAt

  return typeof r === 'string' && !Number.isNaN(Date.parse(r)) ? r : null
}

export type EstadoLimite = { pct: number; reinicio: string | null; ts: number }

// ¿Hay que reescribir limite.json? Sí si no hay anterior, cambió pct o reinicio, o pasó el refresco.
export function debeEscribirLimite(previo: EstadoLimite | undefined, nuevo: EstadoLimite, refrescoMs: number = REFRESCO_LIMITE_MS): boolean {
  if (!previo) return true
  if (previo.pct !== nuevo.pct || previo.reinicio !== nuevo.reinicio) return true

  return nuevo.ts - previo.ts >= refrescoMs
}

let ultimoLimite: EstadoLimite | undefined

async function escribirLimite($: any, pct: number, reinicio: string | null): Promise<void> {
  try {
    if (pct < 0) return
    const nuevo: EstadoLimite = { pct, reinicio, ts: Date.now() }
    if (!debeEscribirLimite(ultimoLimite, nuevo)) return
    await $.fs.write(LIMITE_ARCHIVO, JSON.stringify(nuevo))
    ultimoLimite = nuevo
  } catch {
    // sin archivo de límite: el panel sigue
  }
}

async function leerRegistro($: any): Promise<string> {
  const { size } = await $.fs.stat(REGISTRO)
  const offset = Math.max(0, size - MAX_LECTURA)
  const crudo: string = await $.fs.read(REGISTRO, { offset, length: MAX_LECTURA })
  // Si se cortó por el principio, la primera línea puede estar a medias.
  return offset > 0 ? crudo.slice(crudo.indexOf('\n') + 1) : crudo
}

async function refrescar($: any): Promise<void> {
  try {
    let raw = ''
    try {
      raw = await leerRegistro($)
    } catch {
      raw = ''
    }
    const sesion: string = await $.session.id()
    const clave = `${sesion}\u0000${raw}`
    if (clave === ultimoClave) return
    ultimoClave = clave
    const entradas = entradasDeSesion(raw, sesion)
    await update($, vista, (v: Vista) => ({ ...v, entradas }))
  } catch {
    // nunca romper la sesión
  }
}

// Ventana contra la que mide la app (rawMaxTokens, ya reducida por auto-compactación); si falta, la del modelo (window).
// Sin rawMaxTokens válido se usa window; solo se aceptan números finitos y positivos.
export function limiteCompactacion(ctx: any): number | undefined {
  const ok = (x: unknown): x is number => typeof x === 'number' && Number.isFinite(x) && x > 0
  const raw = ctx?.breakdown?.rawMaxTokens
  if (ok(raw)) return raw

  return ok(ctx?.window) ? ctx.window : undefined
}

// Control de solapamiento de las consultas de uso: una en curso y, como mucho, una repetición pendiente.
export type CtlUso = { enCurso: boolean; repetir: boolean }
export const CTL_USO_INICIAL: CtlUso = { enCurso: false, repetir: false }

// Llega una petición: se lanza solo si no hay otra en curso; si la hay, se anota repetir.
export function pedirUso(c: CtlUso): { ctl: CtlUso; lanzar: boolean } {
  if (c.enCurso) return { ctl: { enCurso: true, repetir: true }, lanzar: false }

  return { ctl: { enCurso: true, repetir: false }, lanzar: true }
}

// Termina la consulta en curso: si hubo peticiones mientras tanto, se lanza una sola más.
export function terminarUso(c: CtlUso): { ctl: CtlUso; lanzar: boolean } {
  if (c.repetir) return { ctl: { enCurso: true, repetir: false }, lanzar: true }

  return { ctl: { enCurso: false, repetir: false }, lanzar: false }
}

let ctlUso: CtlUso = CTL_USO_INICIAL
// Si usage({ breakdown: 'summary' }) falla una vez, no se vuelve a intentar en la sesión.
let sinResumenUso = false

async function consultarUso($: any): Promise<void> {
  try {
    let u: any
    if (sinResumenUso) {
      u = await $.session.usage()
    } else {
      try {
        u = await $.session.usage({ breakdown: 'summary' })
      } catch {
        sinResumenUso = true
        u = await $.session.usage()
      }
    }
    const tokens = typeof u?.context?.tokens === 'number' ? u.context.tokens : 0
    const limite = limiteCincoHoras(u?.rateLimits)
    const ventana = limiteCompactacion(u?.context)
    await escribirLimite($, limite, reinicioCincoHoras(u?.rateLimits))
    await update($, vista, (v: Vista) => conConsumo(v, tokens, limite, ventana))
  } catch {
    // sin datos de uso: el panel sigue
  }
}

// Sin solapar: una respuesta vieja no pisa a una nueva.
async function actualizarUso($: any): Promise<void> {
  const p = pedirUso(ctlUso)
  ctlUso = p.ctl
  if (!p.lanzar) return
  let seguir = true
  while (seguir) {
    await consultarUso($)
    const t = terminarUso(ctlUso)
    ctlUso = t.ctl
    seguir = t.lanzar
  }
}

async function tic($: any): Promise<void> {
  try {
    await update($, vista, (x: Vista) => conTick(x, Date.now()))
    await pararSiInactivo($)
  } catch {
    // nunca romper la sesión
  }
}

function arrancarReloj($: any): void {
  if (reloj) return
  reloj = $.clock.every(1000, () => tic($))
}

// Cancela el reloj solo con el estado recién escrito (nunca con una lectura vieja).
async function pararSiInactivo($: any): Promise<void> {
  if (hayEnCurso(await read($, vista))) return
  reloj?.cancel()
  reloj = undefined
  // Algo pudo empezar mientras se cancelaba: se vuelve a arrancar.
  if (hayEnCurso(await read($, vista))) arrancarReloj($)
}

function arrancarRelojCache($: any): void {
  if (relojCache) return
  relojCache = $.clock.every(TIC_CACHE_MS, () => ticCache($))
}

// Redibuja la cuenta atrás, avisa una vez a los 5 min y se para al caducar.
async function ticCache($: any): Promise<void> {
  try {
    const ms = Date.now()
    const v = await read($, vista)
    const avisar = debeAvisarCache(v, ms, minutosConfigurados())
    await update($, vista, (x: Vista) => ({ ...x, tick: x.tick + 1, cacheAviso: avisar ? true : x.cacheAviso }))
    if (avisar) {
      try {
        $.ui.toast(tx('cacheAviso'))
      } catch {
        // sin toast: queda el color
      }
    }
    // Se decide con el estado actual: una renovación en curso no se queda sin reloj.
    if (debeCancelarRelojCache(await read($, vista), Date.now())) {
      relojCache?.cancel()
      relojCache = undefined
      // Una renovación pudo llegar mientras se cancelaba: se vuelve a armar.
      if (!debeCancelarRelojCache(await read($, vista), Date.now())) arrancarRelojCache($)
    }
  } catch {
    // nunca romper la sesión
  }
}

// Cada petición del agente principal renueva la caché.
async function renovar($: any, f: (v: Vista) => Vista = v => v): Promise<void> {
  const ms = Date.now()
  const min = minutosConfigurados()
  await cambiar($, v => renovarCache(f(v), ms, min))
  arrancarRelojCache($)
}

async function cambiar($: any, f: (v: Vista) => Vista): Promise<void> {
  try {
    await update($, vista, f)
    arrancarReloj($)
    await pararSiInactivo($)
  } catch {
    // nunca bloquear al motor
  }
}

const esDeSubagente = (e: unknown): boolean => !!(e as { agentId?: string }).agentId

let ultimoUsoSubagente = 0

// Mantiene vigente limite.json con un subagente largo (limite.ps1 lo ignora si es viejo); no renueva la caché.
function refrescarPorSubagente($: any): void {
  const ms = Date.now()
  if (ms - ultimoUsoSubagente < REFRESCO_SUBAGENTE_MS) return
  ultimoUsoSubagente = ms
  void actualizarUso($)
}

export const register: Register = (on, options) => {
  opcionesPlugin = options
  fijarIdioma(resolverIdioma(ajuste('AUDIT_IDIOMA'), idiomaLocal()))
  on('session.start', async ($, e, next) => {
    try {
      await $.command.register({
        name: 'auditoria',
        description: tx('comandoDesc'),
      })
      Promise.resolve($.ui.open({ id: PANEL, title: tx('panelTitulo') })).catch(() => {})
      timer?.cancel()
      reloj?.cancel()
      reloj = undefined
      relojCache?.cancel()
      relojCache = undefined
      const ini = cacheAlAbrir(await read($, vista), Date.now())
      if (ini.rearmar === false && ini.vista.cacheFin === undefined) await update($, vista, (x: Vista) => cacheAlAbrir(x, Date.now()).vista)
      if (ini.rearmar) arrancarRelojCache($)
      timer = $.clock.every(5000, () => refrescar($))
      void refrescar($)
      void actualizarUso($)
    } catch {
      // sin panel, la sesión sigue igual
    }

    return next(e)
  })

  on('command.run', { command: 'auditoria' }, async $ => {
    await $.ui.open({ id: PANEL, title: tx('panelTitulo') })

    return { text: tx('panelAbierto') }
  })

  on('turn.start', async ($, e, next) => {
    if (!esDeSubagente(e)) {
      const auto = esTurnoAutomatico(texto((e as { text?: unknown }).text))
      void cambiar($, v => iniciarTurno(v, Date.now(), auto))
    }

    return next(e)
  })

  on('turn.complete', async ($, e, next) => {
    if (!esDeSubagente(e)) {
      const ms = Date.now()
      void renovar($, v => terminarTurno(v, ms))
      void actualizarUso($)
    }

    return next(e)
  })

  on('turn.step', async function* ($, e, next) {
    const r = yield* next(e)
    if (!esDeSubagente(e)) {
      void renovar($)
      void actualizarUso($)
    } else {
      refrescarPorSubagente($)
    }

    return r
  })

  on('tool.call', async ($, e, next) => {
    const id =
      texto((e as { tool_use_id?: unknown }).tool_use_id) || `t${Date.now()}-${Math.random()}`
    const datos = e as unknown as Record<string, unknown>
    const paso = pasoDeHerramienta(datos)
    if (esInterna(texto(datos.tool))) return next(e)
    const act: Activo = {
      id,
      etiqueta: etiquetaHerramienta(datos),
      inicio: Date.now(),
      agente: esAgente(datos),
      sub: esDeSubagente(e),
      paso: esDeSubagente(e) ? undefined : paso,
    }
    void cambiar($, v => iniciarHerramienta(v, act))
    let asincrono = false
    let fallo = true
    try {
      const r = await next(e)
      fallo = llamadaFallida(r)
      asincrono = act.agente === true && esLanzamientoAsync(r)
      if (asincrono) void cambiar($, v => marcarAsync(v, id))

      return r
    } finally {
      if (!asincrono) void cambiar($, v => cerrarLlamada(v, id, texto(datos.tool), fallo, Date.now()))
    }
  })

  on('agent.spawn', async ($, e, next) => {
    const r = await next(e)
    try {
      const agentId = (r as { agentId?: unknown }).agentId
      if (typeof agentId === 'string' && e.tool_use_id) herramientaDeAgente.set(agentId, e.tool_use_id)
    } catch {
      // sin mapa: el informe se asocia por tipo
    }

    return r
  })

  on('agent.report', async ($, e, next) => {
    try {
      const agentId = (e as { agentId?: string }).agentId ?? ''
      const tipo = (e as { subagentType?: string }).subagentType ?? ''
      const idTool = herramientaDeAgente.get(agentId)
      herramientaDeAgente.delete(agentId)
      void cambiar($, v => {
        const id = idAsyncDeInforme(v, idTool, tipo)

        return id ? terminarHerramienta(v, id, Date.now()) : v
      })
    } catch {
      // nunca bloquear al motor
    }

    return next(e)
  })

  on('ui.render', { component: 'Pane', requestId: PANEL }, async ($, e) => {
    const ui: any = $.ui.resolve(e)
    const v = await read($, vista)
    const filas = Math.max(3, ((e as any).viewport?.rows ?? 24) - 4)
    const ms = Date.now()
    if ((e as any).surface === 'desktop') return panelDesktop(ui, v, ms)
    const lineas = armarLineas(v, ms)

    return (
      <ui.Box flexDirection="column">
        {lineas.slice(0, filas).map(l => filaTexto(ui, l, false))}
        {lineas.length > filas && <ui.Text dimColor>… (+{lineas.length - filas})</ui.Text>}
      </ui.Box>
    )
  })
}

// Desktop: cabecera, flujo con filas ricas, aviso y actividad.
function panelDesktop(ui: any, v: Vista, ms: number) {
  return (
    <ui.Box flexDirection="column" gap={1}>
      {cabecera(ui, v, ms)}
      <ui.Box flexDirection="column">
        {filaTexto(ui, subtitulo(tx('flujo')), true)}
        {filasFlujo(v).map(f => filaFlujo(ui, f))}
      </ui.Box>
      {avisoLineas(v).length > 0 && cajaAviso(ui, avisoLineas(v))}
      {lineasActividad(v, ms).length > 0 && (
        <ui.Box flexDirection="column">
          {filaTexto(ui, subtitulo(tx('actividad')), true)}
          {lineasActividad(v, ms).map(l => filaTexto(ui, l, true))}
        </ui.Box>
      )}
    </ui.Box>
  )
}

function cajaAviso(ui: any, lineas: string[]) {
  return (
    <ui.Box flexDirection="column" backgroundColor="diffRemovedDimmed" paddingX={1}>
      {lineas.map(l => (
        <ui.Text key={l} weight="medium">
          {l}
        </ui.Text>
      ))}
    </ui.Box>
  )
}

function filaFlujo(ui: any, f: Fila) {
  const pend = f.estado === 'pendiente' || f.estado === 'na'

  return (
    <ui.Box key={f.paso} flexDirection="column">
      <ui.Box flexDirection="row" justifyContent="space-between">
        <ui.Box flexDirection="row" gap={1}>
          <ui.Text color={COLOR_FILA[f.estado]} dimColor={pend}>
            {ICONO[f.estado]}
          </ui.Text>
          <ui.Text bold={f.estado === 'curso'} dimColor={pend}>
            {f.estado === 'curso' ? `${f.paso}…` : f.paso}
          </ui.Text>
        </ui.Box>
        {f.seg !== undefined && (
          <ui.Text dimColor tabular>
            {f.seg}s
          </ui.Text>
        )}
      </ui.Box>
      {f.motivo && (
        <ui.Box paddingLeft={3}>
          <ui.Text dimColor size="footnote">
            {recorta(f.motivo, 80)}
          </ui.Text>
        </ui.Box>
      )}
    </ui.Box>
  )
}

function filaTexto(ui: any, l: Linea, rico: boolean) {
  // Fuera de desktop: sin size/weight, solo negrita.
  const props = rico
    ? { bold: l.titulo, size: l.size, weight: l.weight }
    : { bold: l.titulo || l.weight === 'bold' }

  return (
    <ui.Text dimColor={l.tenue} color={l.color} {...props}>
      {l.texto}
    </ui.Text>
  )
}

function cabecera(ui: any, v: Vista, ms: number) {
  const c = datosCabecera(v, ms)

  return (
    <ui.Box flexDirection="row" gap={2}>
      <ui.Svg
        source={svgAnillo(c.pct, v.trabajando)}
        alt={c.alt}
        width={86}
        height={86}
        isInteractive
      />
      <ui.Box flexDirection="column">
        <ui.Text weight="medium" color={v.trabajando ? 'success' : undefined} dimColor={!v.trabajando}>
          {c.estado}
        </ui.Text>
        {c.tiempo !== '' && (
          <ui.Text size="title" weight="bold" tabular>
            {c.tiempo}
          </ui.Text>
        )}
        {c.ultimo !== '' && (
          <ui.Box flexDirection="column">
            <ui.Text dimColor>{c.ultimo}</ui.Text>
            <ui.Text dimColor size="footnote">
              {c.tardo}
            </ui.Text>
          </ui.Box>
        )}
        {c.memoria && bloqueMemoria(ui, c.memoria)}
        {c.cache && (
          <ui.Box flexDirection="column">
            <ui.Text color={c.cache.color} weight="medium">
              {c.cache.texto}
            </ui.Text>
            {c.cache.detalle !== '' && (
              <ui.Text dimColor size="footnote">
                {c.cache.detalle}
              </ui.Text>
            )}
          </ui.Box>
        )}
        {c.memoria?.aviso && avisoMemoria(ui, c.memoria)}
      </ui.Box>
    </ui.Box>
  )
}

// Recuadro de aviso del chat largo: amarillo (aviso) o rojo (cambiar de chat).
function avisoMemoria(ui: any, m: DatosMemoria) {
  const rojo = m.nivel === 'cambio'

  return (
    <ui.Box backgroundColor={rojo ? '#fecaca' : '#fde68a'} paddingX={1}>
      <ui.Text color={rojo ? '#7f1d1d' : '#5c4400'} size="footnote" weight="medium">
        {m.aviso}
      </ui.Text>
    </ui.Box>
  )
}

function bloqueMemoria(ui: any, m: DatosMemoria) {
  return (
    <ui.Box flexDirection="column">
      <ui.Text dimColor size="footnote">
        {m.titulo}
      </ui.Text>
      {m.pct !== undefined && <ui.Svg source={svgBarra(m.pct, m.color)} alt={tx('memoriaAlt', m.pct)} width={120} height={6} />}
      <ui.Text dimColor size="footnote">
        {m.texto}
      </ui.Text>
    </ui.Box>
  )
}

type Linea = {
  texto: string
  titulo?: boolean
  tenue?: boolean
  color?: string
  size?: 'caption' | 'footnote' | 'body' | 'heading' | 'title'
  weight?: 'regular' | 'medium' | 'semibold' | 'bold'
}

// Título pequeño y atenuado: no compite con la cabecera ni la línea de tiempo.
const subtitulo = (t: string): Linea => ({ texto: t, tenue: true, size: 'caption' })

// ---- Cabecera (anillo) ----

const VERDE = '#3fb950'
const AMARILLO = '#d29922'
const ROJO = '#f85149'
// Azul de "trabajando": el mismo del arco que gira en el anillo.
const AZUL = '#58a6ff'
const RADIO = 34
const CIRC = 2 * Math.PI * RADIO

// % desde el que el límite de 5 h va en rojo: el umbral de pausa (0 o inválido = 90).
export function umbralRojo(raw: string | undefined = ajuste('AUDIT_LIMITE_PAUSA')): number {
  return entero(raw, /^\d{1,3}$/, 1, 100) ?? PAUSA_DEFECTO
}

// Color del arco del anillo según el % del límite de 5 h.
export function colorAnillo(pct: number, rojo: number = umbralRojo()): string {
  if (pct >= rojo) return ROJO
  if (pct >= 80) return AMARILLO

  return VERDE
}

function arcoLimite(pct: number): string {
  const largo = (CIRC * Math.min(100, Math.max(0, pct))) / 100

  return (
    `<circle cx="43" cy="43" r="${RADIO}" fill="none" stroke="${colorAnillo(pct)}" stroke-width="7" ` +
    `stroke-linecap="round" stroke-dasharray="${largo.toFixed(1)} ${CIRC.toFixed(1)}" ` +
    `transform="rotate(-90 43 43)"/>`
  )
}

const ARCO_GIRO =
  '<circle cx="43" cy="43" r="24" fill="none" stroke="' + AZUL + '" stroke-width="3" ' +
  'stroke-linecap="round" stroke-dasharray="30 121">' +
  '<animateTransform attributeName="transform" type="rotate" from="0 43 43" to="360 43 43" ' +
  'dur="1.2s" repeatCount="indefinite"/></circle>'

// pct < 0: sin dato de 5 h (anillo gris con "—").
export function svgAnillo(pct: number, trabajando: boolean): string {
  const hay = pct >= 0
  const centro = hay ? `${Math.round(pct)}%` : '—'

  return (
    '<svg xmlns="http://www.w3.org/2000/svg" width="86" height="86" viewBox="0 0 86 86">' +
    `<circle cx="43" cy="43" r="${RADIO}" fill="none" stroke="#8b949e" stroke-opacity="0.3" stroke-width="7"/>` +
    (hay ? arcoLimite(pct) : '') +
    (trabajando ? ARCO_GIRO : '') +
    `<text x="43" y="48" text-anchor="middle" font-size="15" font-weight="600" fill="#8b949e">${centro}</text>` +
    '</svg>'
  )
}

// Barra de progreso horizontal de 120x6.
export function svgBarra(pct: number, color: string = colorAnillo(pct)): string {
  const ancho = (120 * Math.min(100, Math.max(0, pct))) / 100

  return (
    '<svg xmlns="http://www.w3.org/2000/svg" width="120" height="6" viewBox="0 0 120 6">' +
    '<rect width="120" height="6" rx="3" fill="#8b949e" fill-opacity="0.3"/>' +
    `<rect width="${ancho.toFixed(1)}" height="6" rx="3" fill="${color}"/>` +
    '</svg>'
  )
}

export function datosCabecera(
  v: Vista,
  ms: number,
): {
  estado: string
  tiempo: string
  ultimo: string
  tardo: string
  memoria?: DatosMemoria
  cache?: DatosCache
  pct: number
  alt: string
} {
  const pct = v.limite5h >= 0 ? Math.round(v.limite5h) : -1
  const estado = v.trabajando ? tx('trabajando') : v.activos.length > 0 ? tx('agentesCurso') : tx('enEspera')
  const tiempo = v.trabajando ? mmss(ms - v.turnoInicio) : ''
  const hayUltimo = !v.trabajando && v.ultimoMs > 0 && !!v.ultimoFin
  const ultimo = hayUltimo ? tx('ultimaRespuesta', horaLocal(v.ultimoFin ?? 0)) : ''
  const tardo = hayUltimo ? tx('tardo', duracionLarga(v.ultimoMs)) : ''
  const lim = pct >= 0 ? tx('limAlt', pct) : tx('limAltSin')

  return { estado, tiempo, ultimo, tardo, memoria: datosMemoria(v), cache: datosCache(v, ms), pct, alt: `${estado}, ${lim}` }
}

// ---- Texto (terminal) ----

export function lineasEstado(v: Vista, ms: number): Linea[] {
  if (!v.trabajando && v.activos.length > 0) {
    const punto = v.tick % 2 === 0 ? '●' : '○'

    return [{ texto: `${punto} ${tx('agentesCurso')} (${v.activos.length})`, titulo: true, color: 'green' }]
  }
  if (!v.trabajando) {
    return [{ texto: `⚪ ${tx('enEspera')}`, titulo: true, tenue: true }]
  }
  const punto = v.tick % 2 === 0 ? '●' : '○'

  return [
    { texto: `${punto} ${tx('trabajando')} · ${mmss(ms - v.turnoInicio)}`, titulo: true, color: 'green' },
  ]
}

// Umbrales del texto: rojo desde el umbral de pausa (90 por defecto), amarillo desde 80, si no normal.
export function colorLimite(pct: number, rojo: number = umbralRojo()): string | undefined {
  if (pct >= rojo) return 'red'
  if (pct >= 80) return 'yellow'

  return undefined
}

export function barra(pct: number, ancho = 10): string {
  const llenos = Math.min(ancho, Math.max(0, Math.round((pct / 100) * ancho)))

  return `${'█'.repeat(llenos)}${'░'.repeat(ancho - llenos)}`
}

export function lineasConsumo(v: Vista): Linea[] {
  const sal: Linea[] = []
  const ahora = Date.now()
  const resumen = lineaResumen(v, ahora)
  if (resumen !== '') sal.push({ texto: resumen, color: datosCache(v, ahora)?.caducada ? 'red' : undefined })
  if (v.limite5h >= 0) {
    const pct = Math.round(v.limite5h)
    sal.push({ texto: `${tx('limite5h')} ${barra(pct)} ${pct}%`, color: colorLimite(pct) })
  }

  return sal.length > 0 ? [subtitulo(tx('consumo')), ...sal] : []
}

// ---- Línea de tiempo ----

const sangria = (sub?: boolean): string => (sub ? '  ' : '')

function lineaHecho(h: Hecho): Linea {
  return {
    texto: `${sangria(h.sub)}✓ ${h.etiqueta} · ${h.seg}s`,
    tenue: true,
    weight: h.agente ? 'bold' : undefined,
  }
}

function lineaActivo(a: Activo, ms: number): Linea {
  return {
    texto: `${sangria(a.sub)}● ${a.etiqueta} · ${seg(ms - a.inicio)}s`,
    color: AZUL,
    weight: a.agente ? 'bold' : 'medium',
  }
}

// Últimas 3 líneas de actividad del turno (hechos viejos arriba, en curso abajo).
export function lineasActividad(v: Vista, ms: number): Linea[] {
  const origen = v.hechos.length > 0 || v.activos.length > 0 ? v.hechos : (v.previos ?? [])
  const hechos = origen.slice(0, MAX_HECHOS).reverse().map(lineaHecho)
  const vivos = v.activos.map(a => lineaActivo(a, ms))

  return [...hechos, ...vivos].slice(-MAX_ACTIVIDAD).map(l => ({ ...l, tenue: true, size: 'footnote' as const }))
}

// ---- Flujo ----

export type EstadoFila = 'pendiente' | 'na' | 'curso' | 'ok' | 'omitido' | 'falta'
export type Fila = { paso: string; estado: EstadoFila; seg?: number; motivo?: string }

const ICONO: Record<EstadoFila, string> = {
  pendiente: '○',
  na: '—',
  curso: '◌',
  ok: '✓',
  omitido: '⚠',
  falta: '✗',
}
const COLOR_FILA: Record<EstadoFila, string | undefined> = {
  pendiente: undefined,
  na: undefined,
  curso: AZUL,
  ok: 'success',
  omitido: 'warning',
  falta: 'error',
}

function filaDeRegistro(paso: string, r: Paso, seg: number | undefined): Fila {
  if (r.estado === 'ok') return { paso, estado: 'ok', seg }
  if (r.estado === 'omitido') return { paso, estado: 'omitido', motivo: r.motivo }
  if (r.estado === 'falta') return { paso, estado: 'falta', motivo: r.motivo }
  if (r.estado === 'na') return { paso, estado: 'na' }

  return { paso, estado: 'pendiente' }
}

// Última entrada del registro que pertenece al último turno (ts >= inicio); sin inicio conocido, la última.
export function entradaDelTurno(v: Vista): Entrada | undefined {
  const ult = v.entradas.at(-1)
  if (!ult || v.ultimoInicio <= 0) return ult
  const t = Date.parse(ult.ts)

  return Number.isNaN(t) || t >= v.ultimoInicio ? ult : undefined
}

function filaDe(v: Vista, paso: string, ult: Entrada | undefined): Fila {
  if (v.activos.some(a => a.paso === paso)) return { paso, estado: 'curso' }
  const seg = v.flujo.find(f => f.paso === paso)?.seg
  const r = ult?.pasos.find(x => x.paso === paso)
  // Un paso que el panel vio terminar manda sobre un "falta"/pendiente del auditor; en commit manda el auditor.
  if (r && !(paso !== 'commit' && seg !== undefined && (r.estado === 'falta' || r.estado === 'pendiente' || r.estado === 'na'))) return filaDeRegistro(paso, r, seg)

  return seg !== undefined ? { paso, estado: 'ok', seg } : { paso, estado: 'pendiente' }
}

// Siempre las 5 filas. En turno: estado en vivo; terminado: lo que dice el auditor.
export function filasFlujo(v: Vista): Fila[] {
  const ult = v.trabajando ? undefined : entradaDelTurno(v)

  return PASOS.map(p => filaDe(v, p, ult))
}

// Aviso: solo si el auditor marcó algún paso como falta.
export function avisoLineas(v: Vista): string[] {
  const ult = v.trabajando ? undefined : entradaDelTurno(v)
  const faltan = (ult?.pasos ?? []).filter(p => p.estado === 'falta').map(p => p.paso)
  if (!ult || faltan.length === 0) return []
  const sal = [tx('falta', faltan.join(', '), ult.avisado ? tx('avisadoLider') : tx('sinAvisar'))]
  if (ult.bloqueos.length > 0) sal.push(tx('bloqueadas', ult.bloqueos.length))

  return sal
}

function lineaFlujo(f: Fila): Linea[] {
  const seg = f.seg !== undefined ? ` · ${f.seg}s` : ''
  const nombre = f.estado === 'curso' ? `${f.paso}…` : f.paso
  const sal: Linea[] = [
    { texto: `${ICONO[f.estado]} ${nombre}${seg}`, color: COLOR_FILA[f.estado], tenue: f.estado === 'pendiente' || f.estado === 'na', weight: f.estado === 'curso' ? 'bold' : undefined },
  ]
  if (f.motivo) sal.push({ texto: `   ${recorta(f.motivo, 80)}`, tenue: true })

  return sal
}

// Cuerpo en texto (terminal): flujo, aviso y actividad.
export function armarCuerpo(v: Vista, ms: number = Date.now()): Linea[] {
  const aviso = avisoLineas(v).map((t): Linea => ({ texto: t, color: 'error' }))
  const act = lineasActividad(v, ms)

  return [
    subtitulo(tx('flujo')),
    ...filasFlujo(v).flatMap(lineaFlujo),
    ...aviso,
    ...(act.length > 0 ? [subtitulo(tx('actividad')), ...act] : []),
  ]
}

// Lógica pura: vista -> líneas en texto (terminal; el corte lo hace quien dibuja).
export function armarLineas(v: Vista, ms: number = Date.now()): Linea[] {
  return [...lineasEstado(v, ms), ...lineasConsumo(v), ...armarCuerpo(v, ms)]
}
