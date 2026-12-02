#!/usr/bin/env node
// Writes index.json from every top-level folder that holds a manifest.json.
// See docs/extensions/repositories.md in the Senpwai repo for the format.
//
//   node scripts/build-index.mjs           regenerate index.json
//   node scripts/build-index.mjs --check   fail if index.json is out of date

import { createHash } from 'node:crypto';
import { existsSync, readdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const INDEX = join(ROOT, 'index.json');
const API_VERSION = 1;
// Limits Senpwai enforces on install.
const MAX_FILE_BYTES = 5 * 1024 * 1024;
const MAX_INDEX_BYTES = 1024 * 1024;
const ID = /^[a-z0-9][a-z0-9_.-]{0,63}$/;
const COLOR = /^#[0-9A-Fa-f]{6}$/;
const PLAIN_NAME = /^[^/\\]+$/;

const errors = [];

/** @param {string} folder @param {string} message */
const fail = (folder, message) => errors.push(`${folder}: ${message}`);

/** @param {string} file */
const sha256 = (file) => createHash('sha256').update(readFileSync(file)).digest('hex');

function repoName() {
  const file = join(ROOT, 'repo.json');
  if (!existsSync(file)) return 'Senpwai Extensions';
  const { name } = JSON.parse(readFileSync(file, 'utf8'));
  if (typeof name !== 'string' || !name.trim()) throw new Error('repo.json: "name" must be a non-empty string');
  return name;
}

/** @param {string} folder */
function readManifest(folder) {
  try {
    return JSON.parse(readFileSync(join(ROOT, folder, 'manifest.json'), 'utf8'));
  } catch (error) {
    fail(folder, `manifest.json is not valid JSON (${error.message})`);
    return null;
  }
}

/**
 * The basics Senpwai refuses outright. The app validates the rest of the
 * manifest when it loads the extension.
 * @param {string} folder @param {any} manifest
 */
function validate(folder, manifest) {
  if (manifest.id !== folder) fail(folder, `id "${manifest.id}" must equal the folder name`);
  if (!ID.test(folder)) fail(folder, 'id must match [a-z0-9][a-z0-9_.-]*');
  if (manifest.apiVersion !== API_VERSION) fail(folder, `apiVersion must be ${API_VERSION}`);
  for (const key of ['name', 'version']) {
    if (typeof manifest[key] !== 'string' || !manifest[key]) fail(folder, `"${key}" must be a non-empty string`);
  }
  if (!Array.isArray(manifest.hosts)) fail(folder, '"hosts" must be a list');
  if (!Array.isArray(manifest.sources) || manifest.sources.length === 0) {
    fail(folder, '"sources" must list at least one source');
  } else {
    for (const source of manifest.sources) {
      if (source.priority !== undefined && !Number.isInteger(source.priority)) {
        fail(folder, `source "${source.id}": "priority" must be an integer`);
      }
    }
  }
  if (manifest.icon !== undefined) {
    const icon = manifest.icon;
    if (typeof icon !== 'string' || !PLAIN_NAME.test(icon) || !icon.endsWith('.png')) {
      fail(folder, '"icon" must be the file name of a PNG in the extension folder');
    } else if (!existsSync(join(ROOT, folder, icon))) {
      fail(folder, `icon ${icon} does not exist`);
    }
  }
  if (manifest.color !== undefined && !COLOR.test(manifest.color)) {
    fail(folder, '"color" must be #RRGGBB');
  }
}

/** Every file the extension ships, required files first. @param {string} folder */
function hashFiles(folder) {
  const names = readdirSync(join(ROOT, folder)).filter((name) => !name.startsWith('.'));
  for (const required of ['manifest.json', 'index.js']) {
    if (!names.includes(required)) fail(folder, `missing ${required}`);
  }
  const order = (name) => ['manifest.json', 'index.js'].indexOf(name) >>> 0;
  names.sort((a, b) => order(a) - order(b) || a.localeCompare(b));
  /** @type {Record<string, string>} */
  const files = {};
  for (const name of names) {
    const file = join(ROOT, folder, name);
    const stat = statSync(file);
    // Senpwai installs plain file names only.
    if (!stat.isFile()) {
      fail(folder, `${name} is not a file; extensions can't ship folders`);
      continue;
    }
    if (stat.size > MAX_FILE_BYTES) fail(folder, `${name} is over 5 MB`);
    files[name] = sha256(file);
  }
  return files;
}

function buildIndex() {
  const folders = readdirSync(ROOT, { withFileTypes: true })
    .filter((entry) => entry.isDirectory() && !entry.name.startsWith('.'))
    .map((entry) => entry.name)
    .filter((name) => existsSync(join(ROOT, name, 'manifest.json')))
    .sort();
  const extensions = [];
  for (const folder of folders) {
    const manifest = readManifest(folder);
    if (!manifest) continue;
    validate(folder, manifest);
    extensions.push({
      id: manifest.id,
      name: manifest.name,
      version: manifest.version,
      apiVersion: manifest.apiVersion,
      path: folder,
      files: hashFiles(folder),
    });
  }
  return { formatVersion: 1, name: repoName(), extensions };
}

const check = process.argv.includes('--check');
const text = `${JSON.stringify(buildIndex(), null, 2)}\n`;
if (errors.length > 0) {
  for (const error of errors) console.error(error);
  process.exit(1);
}
if (Buffer.byteLength(text) > MAX_INDEX_BYTES) {
  console.error('index.json would be over 1 MB');
  process.exit(1);
}
if (check) {
  const current = existsSync(INDEX) ? readFileSync(INDEX, 'utf8') : '';
  if (current !== text) {
    console.error('index.json is out of date. Run: node scripts/build-index.mjs');
    process.exit(1);
  }
  console.log('index.json is up to date');
} else {
  writeFileSync(INDEX, text);
  console.log(`Wrote index.json with ${JSON.parse(text).extensions.length} extensions`);
}
