import { createInertiaApp } from '@inertiajs/react'
import { howdyLive } from '@howdy/inertia'

createInertiaApp({ pages: './Pages', live: howdyLive() })
