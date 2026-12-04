export interface LiveChannel {
  name: string
  type: 'public' | 'private' | 'presence' | string
}

export interface HowdyLiveTransport {
  subscribeToChannel(channel: LiveChannel, handler: (payload: unknown) => void): () => void
  socketId(): string | null
  onStatusChange(listener: (connected: boolean) => void): () => void
}

/**
 * Live props over the socket `live.socket` serves. Pass it to
 * `createInertiaApp({ live: howdyLive() })`. `url` is where the socket is
 * mounted, `/inertia/live` by default.
 */
export function howdyLive(url?: string): HowdyLiveTransport
