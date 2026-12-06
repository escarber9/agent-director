export type Paso = { paso: string; estado: string; motivo: string }

export type Entrada = {
  ts: string
  estado: string
  pasos: Paso[]
  avisado: boolean
  bloqueos: string[]
}

export type Activo = {
  id: string
  etiqueta: string
  inicio: number
  agente?: boolean
  sub?: boolean
  paso?: string
  // Agente lanzado en segundo plano: sigue en curso hasta su informe de fin.
  asincrono?: boolean
}

export type Hecho = { etiqueta: string; seg: number; agente?: boolean; sub?: boolean }

// Paso del flujo ya terminado en el turno actual, con su duración.
export type PasoVivo = { paso: string; seg: number }

export type Vista = {
  entradas: Entrada[]
  trabajando: boolean
  turnoInicio: number
  // Inicio (ms) del último turno, se conserva al terminar; 0 = desconocido.
  ultimoInicio: number
  ultimoMs: number
  activos: Activo[]
  hechos: Hecho[]
  flujo: PasoVivo[]
  // Pasos/hechos de agentes async terminados fuera de turno: el turno siguiente los hereda.
  herencia?: { flujo: PasoVivo[]; hechos: Hecho[] }
  // Últimos hechos del turno anterior, por si el nuevo aún no tiene.
  previos?: Hecho[]
  tokens: number
  // Ventana de contexto (de $.session.usage().context.window); ausente = desconocida.
  ventana?: number
  // Fin (ms) de la caché de prompts; ausente = sin datos.
  cacheFin?: number
  // Ya se avisó a los 5 min en este periodo de caché.
  cacheAviso?: boolean
  // Fin (ms) del último turno.
  ultimoFin?: number
  limite5h: number
  tick: number
}

declare module 'claude-code' {
  interface PluginState {
    'agent-director': { vista: Shaped<Vista> }
  }
}
