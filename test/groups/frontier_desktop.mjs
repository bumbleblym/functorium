import { findingsJourney } from './expedition.mjs'

export default async function frontierDesktop(session) {
  await session.run('frontier_desktop', () => findingsJourney(session, 1280, 820))
}
