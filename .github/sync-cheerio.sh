#!/usr/bin/env bash
set -euo pipefail

git fetch --no-tags https://github.com/cheeriojs/cheerio.git "${1:-main}"
upstream=$(git rev-parse FETCH_HEAD)
if git merge-base --is-ancestor "$upstream" HEAD; then
  exit 0
fi

git config user.name 'github-actions[bot]'
git config user.email '41898282+github-actions[bot]@users.noreply.github.com'
git merge --no-ff --no-commit -X theirs "$upstream"
# Only the fork controls automation. Take upstream manifests together, then
# reapply the fork metadata so upstream version bumps do not cause conflicts.
git restore --source=HEAD --staged --worktree -- .github/workflows .github/sync-cheerio.sh
git restore --source="$upstream" --staged --worktree -- package.json package-lock.json
node --input-type=module <<'NODE'
import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';

const fork = JSON.parse(execFileSync('git', ['show', 'HEAD:package.json']));
const manifest = JSON.parse(readFileSync('package.json'));
const lock = JSON.parse(readFileSync('package-lock.json'));
const undici = lock.packages['node_modules/undici'].version;
const minimum = '8.14.1';
const stableVersion = /^\d+\.\d+\.\d+$/;
const versions = new Intl.Collator('en', { numeric: true });
if (!stableVersion.test(undici) || versions.compare(undici, minimum) < 0) {
  throw new Error('Expected stable undici >= ' + minimum);
}
const [base, revision] = fork.version.split('-probeo.');
const next = base === manifest.version ? Number(revision) + 1 : 1;
const identity = { name: fork.name, version: `${manifest.version}-probeo.${next}` };
Object.assign(manifest, identity, { repository: fork.repository, publishConfig: fork.publishConfig });
Object.assign(lock, identity);
Object.assign(lock.packages[''], identity);
for (const metadata of [manifest, lock.packages['']]) {
  metadata.engines.node = fork.engines.node;
  metadata.dependencies.undici = undici;
}
writeFileSync('package.json', JSON.stringify(manifest, null, 2) + '\n');
writeFileSync('package-lock.json', JSON.stringify(lock, null, 2) + '\n');
NODE
git add package.json package-lock.json
git commit -m "Sync cheeriojs/cheerio at $upstream"
echo "upstream=$upstream" >> "$GITHUB_OUTPUT"
