import { allowedVideoLink } from './oneDrive'
import { readSnapshot } from './github'

async function setup() {
  const status = document.querySelector<HTMLParagraphElement>('#status')!
  const response = await fetch(new URL('data/courtside.json', document.baseURI))
  if (!response.ok) throw new Error('Could not load the clips.')
  const { highlights } = readSnapshot(await response.json())

  const choices = new Map<string, string>()
  const picker = document.querySelector<HTMLSelectElement>('#clip')!
  for (const clip of highlights) {
    const link = allowedVideoLink(clip.embed_url)
    if (!link) continue
    choices.set(clip.id, link)
    picker.add(new Option(clip.title, clip.id))
  }
  if (!choices.size) {
    status.textContent = 'There are no published OneDrive clips to test.'
    return
  }

  const frame = document.querySelector<HTMLDivElement>('#frame')!
  const outside = document.querySelector<HTMLAnchorElement>('#outside')!
  const selected = () => choices.get(picker.value)!
  const update = () => {
    frame.replaceChildren()
    outside.href = selected()
  }
  picker.addEventListener('change', update)
  document.getElementById('inside')!.addEventListener('click', () => {
    const player = document.createElement('iframe')
    player.src = selected()
    player.title = 'Embedded OneDrive test player'
    player.allow = 'autoplay; fullscreen; picture-in-picture'
    player.allowFullscreen = true
    player.referrerPolicy = 'no-referrer'
    frame.replaceChildren(player)
  })
  update()
  status.hidden = true
  document.getElementById('tests')!.hidden = false
}

void setup().catch(() => {
  document.querySelector('#status')!.textContent = 'Could not load the clips. Refresh and try again.'
})
