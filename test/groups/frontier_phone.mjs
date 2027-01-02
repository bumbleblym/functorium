import { findingsJourney } from './expedition.mjs'

export default async function frontierPhone(session) {
  await session.run('frontier_phone', () => findingsJourney(session, 320, 568))
}
