// node:test's describe / it return Promises, but the test runner manages them, so they need no await
/* eslint-disable @typescript-eslint/no-floating-promises */
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { describe, it } from 'node:test'

// eslint-disable-next-line unicorn/prefer-module
const REPOSITORY_ROOT = path.join(__dirname, '..')

/**
 * Extracts the first capture group of `pattern` from a repository file.
 * @param file - Path relative to the repository root
 * @returns The captured version string
 * @throws If the file does not match `pattern`, naming the file and pattern
 */
function readVersion(file: string, pattern: RegExp): string {
  const content = fs.readFileSync(path.join(REPOSITORY_ROOT, file), 'utf8')
  const version = pattern.exec(content)?.[1]
  assert.ok(version, `${file} does not match ${pattern.toString()}`)
  return version
}

describe('pnpm version pin', () => {
  it('uses the packageManager version in the Dockerfile pnpm image tag', () => {
    const dockerfileVersion = readVersion(
      'Dockerfile',
      /^FROM ghcr\.io\/pnpm\/pnpm:(\d+\.\d+\.\d+)-alpine AS pnpm$/m
    )
    const packageManagerVersion = readVersion(
      'package.json',
      /"packageManager": "pnpm@(\d+\.\d+\.\d+)(?:\+[^"]*)?"/
    )
    assert.equal(dockerfileVersion, packageManagerVersion)
  })
})
