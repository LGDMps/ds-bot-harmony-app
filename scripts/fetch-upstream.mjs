// Fetches the pinned upstream source and applies the patches in patches/.
// Usage: node scripts/fetch-upstream.mjs [target-dir]
import { spawnSync } from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'

const root = path.resolve(import.meta.dirname, '..')
const spec = JSON.parse(fs.readFileSync(path.join(root, 'patches', 'upstream.json'), 'utf8'))
const target = path.resolve(root, process.argv[2] ?? '.upstream')

const run = (args, cwd) => {
  const result = spawnSync('git', args, { cwd, stdio: 'inherit' })
  if (result.error) throw result.error
  if (result.status !== 0) {
    console.error(`failed: git ${args.join(' ')}`)
    process.exit(result.status ?? 1)
  }
}

if (!fs.existsSync(path.join(target, '.git'))) {
  run(['clone', spec.repository, target], root)
} else {
  run(['fetch', 'origin'], target)
}

// --force, so a tree left over from an earlier run still starts clean.
run(['checkout', '--detach', '--force', spec.commit], target)
run(['reset', '--hard', spec.commit], target)

for (const name of spec.patches) {
  run(['apply', '--verbose', path.join(root, 'patches', name)], target)
}

console.log(`\nupstream ${spec.version} (${spec.commit.slice(0, 8)}) patched at ${target}`)
console.log('next: cd .upstream/mobile && npm ci && npx expo export -p web')
