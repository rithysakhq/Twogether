// Generated with npm run types on disposable PostgreSQL. Do not edit.
export type Json = null | string | boolean | number | Json[] | { [key: string]: Json }

export type Database = {
  public: {
    Tables: Record<never, never>
    Views: Record<never, never>
    Functions: {
      together_v1: { Args: { op: string, arg?: Json }, Returns: Json }
    }
    Enums: Record<never, never>
    CompositeTypes: Record<never, never>
  }
}

// Server rows for migration review. Dates use ISO strings, bytea uses raw bytes.
// These private relations have no public client read or write interface.
export type PrivateRows = {
  attempts: {
    actor: string
    purpose: string
    start_at: string
    attempts: number
  }
  clips: {
    pair: string
    day: string
    author: string
    bytes: Uint8Array
  }
  days: {
    pair: string
    day: string
    prompt: string
    skip_one: boolean
    skip_two: boolean
    completed_at: string | null
    run_length: number
  }
  deletion_requests: {
    person: string
    requested_at: string
  }
  favourites: {
    pair: string
    day: string
    person: string
  }
  invitations: {
    owner_id: string
    code_hash: Uint8Array
    expires_at: string
    revision: string
  }
  members: {
    person: string
    pair: string
  }
  notes: {
    pair: string
    day: string
    author: string
    body: string
    has_voice: boolean
    reaction: string | null
  }
  pairs: {
    id: string
    first_id: string
    second_id: string
    zone: string
    since: string
    ended_at: string | null
    visit_day: string | null
  }
  people: {
    id: string
    name: string
    zone: string
    created_at: string
    question_language: string
  }
  prompts: {
    id: string
    ordinal: number
    question: string
    spanish: string
  }
}
