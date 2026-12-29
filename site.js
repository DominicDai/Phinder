const select = selector => document.querySelectorAll(selector)
const toggle = document.querySelector('#language')
const translations = [...select('[data-en]')].map(node => [node, node.textContent])
const title = document.title
function language(en) {
  document.documentElement.lang = en ? 'en' : 'zh-Hans'
  document.title = en ? 'Phinder — Photo review and HEVC video encoding for Mac' : title
  toggle.lang = en ? 'zh-Hans' : 'en'
  toggle.textContent = en ? '中文' : 'EN'
  translations.forEach(([node, zh]) => { node.textContent = en ? node.dataset.en : zh })
}
toggle.onclick = () => language(document.documentElement.lang !== 'en')
if (!navigator.language.startsWith('zh')) language(true)
const tabs = select('.switch button')
tabs.forEach((button, index) => {
  button.onclick = () => {
    tabs.forEach((tab, i) => {
      tab.setAttribute('aria-pressed', String(i === index))
      select('.screen img')[i].hidden = i !== index
      select('figcaption span')[i].hidden = i !== index
    })
  }
})
const rate = document.querySelector('#rate')
const mins = document.querySelector('#mins')
function estimate() {
  document.querySelector('#mbps').textContent = rate.value + ' Mbps'
  document.querySelector('#time').textContent = mins.value + ' min'
  const mb = rate.value * mins.value * 60 / 8
  document.querySelector('output').textContent = mb >= 1000 ? (mb/1000).toFixed(2) + ' GB' : mb + ' MB'
}
rate.oninput = mins.oninput = estimate
estimate()

// Keep the pinned download links if GitHub is unavailable or a release is incomplete.
fetch('https://api.github.com/repos/DominicDai/Phinder/releases/latest')
  .then(response => response.json())
  .then(({ tag_name: tag, assets }) => {
    if (!/^v\d+\.\d+\.\d+$/.test(tag)) return
    const urls = ['AppleSilicon-arm64','Intel-x86_64'].map(cpu =>
      'https://github.com/DominicDai/Phinder/releases/download/' + tag + '/Phinder-' + tag.slice(1) + '-' + cpu + '.dmg')
    if (!urls.every(url => assets.some(a => a.browser_download_url === url))) return
    select('.downloads a').forEach((a,i) => { a.href = urls[i] })
    document.querySelector('.release').textContent = tag + ' ↗'
  }).catch(() => {})
