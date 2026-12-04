import { createInertiaApp } from '@inertiajs/react'
import { howdyLive } from './howdy-live'

createInertiaApp({ pages: './Pages', live: howdyLive() })
