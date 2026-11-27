// Copies the exported web app into the HarmonyOS rawfile bundle.
// Usage: node scripts/pack-web.mjs <path-to-dist>
import fs from 'node:fs'
import path from 'node:path'

const source = process.argv[2]
if (!source) {
  console.error('usage: node scripts/pack-web.mjs <path-to-web-dist>')
  process.exit(2)
}
const src = path.resolve(source)
if (!fs.existsSync(path.join(src, 'index.html'))) {
  console.error(`not a web export (index.html missing): ${src}`)
  process.exit(2)
}
const dst = path.resolve(import.meta.dirname, '..', 'harmony', 'entry', 'src', 'main', 'resources', 'rawfile', 'web')
fs.rmSync(dst, { recursive: true, force: true })
fs.mkdirSync(dst, { recursive: true })
fs.cpSync(src, dst, { recursive: true })

// Native-looking text fields: no browser focus ring, no resize handle.
const htmlPath = path.join(dst, 'index.html')
const style = '<style id="dsbot-harmony">textarea:focus,input:focus,select:focus{outline:none!important}textarea{resize:none}</style>'
const html = fs.readFileSync(htmlPath, 'utf8')
if (!html.includes('dsbot-harmony')) {
  fs.writeFileSync(htmlPath, html.replace('</head>', `${style}</head>`))
}

let files = 0
let bytes = 0
const walk = dir => {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name)
    if (entry.isDirectory()) walk(full)
    else {
      files += 1
      bytes += fs.statSync(full).size
    }
  }
}
walk(dst)
console.log(`packed ${files} files (${(bytes / 1024 / 1024).toFixed(1)} MB) into ${dst}`)
