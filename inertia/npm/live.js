// Live props over a howdy WebSocket, from `live.socket` in howdy/inertia/live.
// Pass it to Inertia: `createInertiaApp({ pages: "./Pages", live: howdyLive() })`.
//
// It connects on the first live prop, reconnects with backoff after a
// dropped connection and listens on every channel again; Inertia then
// reloads the live props, so nothing is missed.
export function howdyLive(url = '/inertia/live') {
  const channels = new Map()
  const statusListeners = new Set()
  let socket = null
  let socketId = null
  let connected = false
  let retries = 0

  const keyOf = (channel) => `${channel.type}:${channel.name}`
  const send = (message) => {
    if (socket?.readyState === WebSocket.OPEN) socket.send(JSON.stringify(message))
  }
  const subscribe = ({ name, type }) => send({ type: 'subscribe', channel: { name, type } })
  const setConnected = (value) => {
    connected = value
    statusListeners.forEach((listener) => listener(value))
  }

  function connect() {
    const target = new URL(url, globalThis.location?.href)
    if (target.protocol === 'http:') target.protocol = 'ws:'
    if (target.protocol === 'https:') target.protocol = 'wss:'
    socket = new WebSocket(target)
    socket.onmessage = ({ data }) => {
      const message = JSON.parse(data)
      if (message.type === 'connected') {
        socketId = message.socketId
        retries = 0
        channels.forEach(({ channel }) => subscribe(channel))
        setConnected(true)
      } else if (message.type === 'event') {
        channels.get(message.channel)?.handlers.forEach((handler) => handler(message.payload))
      } else if (message.type === 'rejected') {
        console.warn(`Not allowed to listen on ${message.channel}`)
      }
    }
    socket.onclose = () => {
      socketId = null
      if (connected) setConnected(false)
      setTimeout(connect, Math.min(1000 * 2 ** retries++, 30000))
    }
  }

  return {
    socketId: () => socketId,
    onStatusChange(listener) {
      statusListeners.add(listener)
      return () => statusListeners.delete(listener)
    },
    subscribeToChannel(channel, handler) {
      if (!socket) connect()
      const key = keyOf(channel)
      let entry = channels.get(key)
      if (!entry) {
        entry = { channel, handlers: new Set() }
        channels.set(key, entry)
        subscribe(channel)
      }
      entry.handlers.add(handler)
      return () => {
        entry.handlers.delete(handler)
        if (entry.handlers.size === 0) {
          channels.delete(key)
          send({ type: 'unsubscribe', channel: { name: channel.name, type: channel.type } })
        }
      }
    },
  }
}
