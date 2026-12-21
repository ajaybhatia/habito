#!/usr/bin/env node
import { createHash } from "node:crypto";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, mkdirSync, writeFileSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const OUTPUT_PATH = join(ROOT, "habito", "Resources", "ifct", "foods.json");
const MEASURES_PATH = join(ROOT, "habito", "Resources", "ifct", "household-measures.json");
const LOCK_PATH = join(ROOT, "scripts", "ingest-ifct.lock.json");

const PACKAGES = {
  compositions: {
    name: "@ifct2017/compositions",
    version: "2.0.9",
    tarball: "https://registry.npmjs.org/@ifct2017/compositions/-/compositions-2.0.9.tgz",
  },
  columns: {
    name: "@ifct2017/columns",
    version: "2.0.13",
    tarball: "https://registry.npmjs.org/@ifct2017/columns/-/columns-2.0.13.tgz",
  },
};

const REQUIRED_COLUMNS = ["code", "name", "scie", "lang", "grup", "tags", "enerc", "protcnt", "choavldf", "fatce", "fibtg"];
const EXCLUDED_GROUPS = new Set(["Edible Oils and Fats"]);
const EXPECTED_FOOD_COUNT = 528;
const KJ_PER_KCAL = 4.184;

const SPOT_CHECKS = [
  { id: "A015", nameIncludes: "rice, raw, milled", energy: [340, 375], protein: [6, 10], carbs: [72, 83] },
  { id: "A019", nameIncludes: "wheat flour, atta", energy: [305, 345], protein: [9, 13], carbs: [58, 72] },
  { id: "B021", nameIncludes: "red gram, dal", energy: [310, 355], protein: [19, 25], carbs: [50, 62] },
  { id: "L002", nameIncludes: "milk, whole, cow", energy: [60, 85], protein: [2.5, 4.5], carbs: [4, 6.5] },
  { id: "M004", nameIncludes: "egg, poultry, whole, boiled", energy: [130, 170], protein: [11, 16], fat: [8, 13] },
];

function sha256Hex(data) {
  return createHash("sha256").update(data).digest("hex");
}

function parseCsvLine(line) {
  const out = [];
  let cur = "";
  let inQuotes = false;
  for (let i = 0; i < line.length; i++) {
    const ch = line[i];
    if (inQuotes) {
      if (ch === '"' && line[i + 1] === '"') {
        cur += '"';
        i++;
      } else if (ch === '"') {
        inQuotes = false;
      } else {
        cur += ch;
      }
    } else if (ch === '"') {
      inQuotes = true;
    } else if (ch === ",") {
      out.push(cur);
      cur = "";
    } else {
      cur += ch;
    }
  }
  out.push(cur);
  return out;
}

function parseCsv(text, normalizeHeader = (h) => h.trim()) {
  const lines = text.split(/\r?\n/).filter((l) => l.length > 0);
  if (lines.length < 2) {
    throw new Error("CSV contains fewer than 2 non-empty lines");
  }
  const header = parseCsvLine(lines[0]).map(normalizeHeader);
  const rows = lines.slice(1).map((line) => {
    const values = parseCsvLine(line);
    const row = {};
    for (let i = 0; i < header.length; i++) {
      row[header[i]] = values[i] ?? "";
    }
    return row;
  });
  return { header, rows };
}

function round(value, decimals) {
  const factor = 10 ** decimals;
  return Math.round(value * factor) / factor;
}

function parseNonNegative(raw, field, id) {
  const num = Number(raw);
  if (raw === "" || !Number.isFinite(num) || num < 0) {
    throw new Error(`Invalid numeric value for ${id}.${field}: ${JSON.stringify(raw)}`);
  }
  return num;
}

function validateDataset(foods) {
  if (!Array.isArray(foods) || foods.length !== EXPECTED_FOOD_COUNT) {
    throw new Error(`Expected ${EXPECTED_FOOD_COUNT} foods, got ${Array.isArray(foods) ? foods.length : typeof foods}`);
  }

  const byId = new Map();
  for (const food of foods) {
    if (!food.id || typeof food.id !== "string") throw new Error("Food missing string id");
    if (byId.has(food.id)) throw new Error(`Duplicate food id: ${food.id}`);
    if (!food.name || typeof food.name !== "string") throw new Error(`Food ${food.id} missing name`);
    if (!food.group || typeof food.group !== "string") throw new Error(`Food ${food.id} missing group`);
    if (!Array.isArray(food.tags)) throw new Error(`Food ${food.id} tags must be an array`);
    if (!food.per100g || typeof food.per100g !== "object") throw new Error(`Food ${food.id} missing per100g`);

    for (const key of ["energyKcal", "proteinG", "carbsG", "fatG", "fiberG"]) {
      const val = food.per100g[key];
      if (typeof val !== "number" || !Number.isFinite(val) || val < 0) {
        throw new Error(`Food ${food.id} invalid per100g.${key}: ${val}`);
      }
    }
    if (food.per100g.energyKcal <= 0) {
      throw new Error(`Food ${food.id} (${food.name}) has non-positive energyKcal: ${food.per100g.energyKcal}`);
    }
    byId.set(food.id, food);
  }

  for (const check of SPOT_CHECKS) {
    const food = byId.get(check.id);
    if (!food) throw new Error(`Spot-check missing food ${check.id}`);
    if (!food.name.toLowerCase().includes(check.nameIncludes)) {
      throw new Error(`Spot-check ${check.id} unexpected name: ${food.name}`);
    }
    const ranges = [
      ["energyKcal", check.energy],
      ["proteinG", check.protein],
      ["carbsG", check.carbs],
      ["fatG", check.fat],
    ];
    for (const [key, range] of ranges) {
      if (!range) continue;
      const val = food.per100g[key];
      if (val < range[0] || val > range[1]) {
        throw new Error(`Spot-check ${check.id}.${key}=${val} outside [${range[0]}, ${range[1]}]`);
      }
    }
  }

  return byId;
}

function validateHouseholdMeasures(byId) {
  if (!existsSync(MEASURES_PATH)) return;
  const doc = JSON.parse(readFileSync(MEASURES_PATH, "utf8"));
  if (!Array.isArray(doc.measures) || doc.measures.length === 0) {
    throw new Error("household-measures.json must contain a non-empty measures array");
  }
  for (const entry of doc.measures) {
    if (!byId.has(entry.foodId)) {
      throw new Error(`household-measures.json references unknown foodId: ${entry.foodId}`);
    }
    if (!entry.label || typeof entry.label !== "string") {
      throw new Error(`household-measures.json entry for ${entry.foodId} missing label`);
    }
    if (typeof entry.grams !== "number" || !Number.isFinite(entry.grams) || entry.grams <= 0) {
      throw new Error(`household-measures.json entry ${entry.foodId} (${entry.label}) invalid grams: ${entry.grams}`);
    }
    if (!entry.sourceNote || typeof entry.sourceNote !== "string") {
      throw new Error(`household-measures.json entry ${entry.foodId} (${entry.label}) missing sourceNote`);
    }
  }
}

function checkMode() {
  if (!existsSync(OUTPUT_PATH)) throw new Error(`Missing output file: ${OUTPUT_PATH}`);
  if (!existsSync(LOCK_PATH)) throw new Error(`Missing lock file: ${LOCK_PATH}`);

  const raw = readFileSync(OUTPUT_PATH);
  const parsed = JSON.parse(raw.toString("utf8"));
  const lock = JSON.parse(readFileSync(LOCK_PATH, "utf8"));

  if (!parsed.metadata || typeof parsed.metadata !== "object") {
    throw new Error("foods.json missing metadata");
  }
  const byId = validateDataset(parsed.foods);
  const foodsSha256 = sha256Hex(JSON.stringify(parsed.foods));
  const fileSha256 = sha256Hex(raw);

  if (parsed.metadata.foodCount !== parsed.foods.length) {
    throw new Error(`metadata.foodCount (${parsed.metadata.foodCount}) != foods.length (${parsed.foods.length})`);
  }
  if (parsed.metadata.sha256 !== foodsSha256) {
    throw new Error(`metadata.sha256 mismatch: expected ${foodsSha256}, got ${parsed.metadata.sha256}`);
  }
  if (lock.output?.foodsSha256 !== foodsSha256) {
    throw new Error(`lock foodsSha256 mismatch: expected ${lock.output?.foodsSha256}, got ${foodsSha256}`);
  }
  if (lock.output?.fileSha256 !== fileSha256) {
    throw new Error(`lock fileSha256 mismatch: expected ${lock.output?.fileSha256}, got ${fileSha256}`);
  }

  validateHouseholdMeasures(byId);
  console.log(`OK: ${parsed.foods.length} foods verified (sha256: ${foodsSha256.slice(0, 12)}…)`);
}

async function fetchTarball(pkg, destDir) {
  const res = await fetch(pkg.tarball);
  if (!res.ok) throw new Error(`Failed to fetch ${pkg.tarball}: HTTP ${res.status}`);
  const buf = Buffer.from(await res.arrayBuffer());
  const hash = sha256Hex(buf);
  const tgzPath = join(destDir, `${pkg.name.replace("/", "__")}.tgz`);
  const extractDir = join(destDir, pkg.name.replace("/", "__"));
  writeFileSync(tgzPath, buf);
  mkdirSync(extractDir, { recursive: true });
  execFileSync("tar", ["-xzf", tgzPath, "-C", extractDir, "--strip-components=1"]);
  return { extractDir, sha256: hash };
}

async function ingestMode() {
  const workDir = mkdtempSync(join(tmpdir(), "habito-ifct-"));
  try {
    const existingLock = existsSync(LOCK_PATH) ? JSON.parse(readFileSync(LOCK_PATH, "utf8")) : null;

    const comp = await fetchTarball(PACKAGES.compositions, workDir);
    const cols = await fetchTarball(PACKAGES.columns, workDir);

    if (existingLock?.packages) {
      for (const [key, info] of [["compositions", comp], ["columns", cols]]) {
        const expected = existingLock.packages[PACKAGES[key].name]?.sha256;
        if (expected && info.sha256 !== expected) {
          throw new Error(`Tarball SHA-256 mismatch for ${PACKAGES[key].name}@${PACKAGES[key].version}`);
        }
      }
    }

    const colCsv = parseCsv(readFileSync(join(cols.extractDir, "index.csv"), "utf8"));
    const knownCols = new Set(colCsv.rows.map((r) => r.code.trim()));
    for (const req of REQUIRED_COLUMNS) {
      if (!knownCols.has(req)) {
        throw new Error(`Required column "${req}" missing from @ifct2017/columns@${PACKAGES.columns.version}`);
      }
    }

    const compCsv = parseCsv(
      readFileSync(join(comp.extractDir, "index.csv"), "utf8"),
      (h) => h.split(";").pop().trim()
    );
    const headerSet = new Set(compCsv.header);
    for (const req of REQUIRED_COLUMNS) {
      if (!headerSet.has(req)) {
        throw new Error(`Required column "${req}" missing from @ifct2017/compositions@${PACKAGES.compositions.version}`);
      }
    }

    const foods = compCsv.rows
      .filter((row) => !EXCLUDED_GROUPS.has(row.grup.trim()))
      .map((row) => {
        const id = row.code.trim();
        const energyKj = parseNonNegative(row.enerc, "enerc", id);
        const proteinG = parseNonNegative(row.protcnt, "protcnt", id);
        const carbsG = parseNonNegative(row.choavldf, "choavldf", id);
        const fatG = parseNonNegative(row.fatce, "fatce", id);
        const fiberG = parseNonNegative(row.fibtg, "fibtg", id);
        return {
          id,
          name: row.name.trim(),
          scientificName: row.scie.trim(),
          localNames: row.lang.trim(),
          group: row.grup.trim(),
          tags: row.tags
            .trim()
            .split(/\s+/)
            .filter(Boolean),
          per100g: {
            energyKcal: round(energyKj / KJ_PER_KCAL, 1),
            proteinG: round(proteinG, 2),
            carbsG: round(carbsG, 2),
            fatG: round(fatG, 2),
            fiberG: round(fiberG, 2),
          },
        };
      });

    const byId = validateDataset(foods);
    const foodsSha256 = sha256Hex(JSON.stringify(foods));

    const output = {
      metadata: {
        source: "ICMR-NIN Indian Food Composition Tables 2017",
        datasetPackage: `${PACKAGES.compositions.name}@${PACKAGES.compositions.version}`,
        columnsPackage: `${PACKAGES.columns.name}@${PACKAGES.columns.version}`,
        license: "MIT",
        sha256: foodsSha256,
        foodCount: foods.length,
        attribution:
          "Nutrition data from ICMR-NIN Indian Food Composition Tables 2017 (National Institute of Nutrition, Hyderabad). " +
          `Packaged dataset by ${PACKAGES.compositions.name}@${PACKAGES.compositions.version} (MIT).`,
      },
      foods,
    };

    const outputJson = JSON.stringify(output, null, 2) + "\n";
    mkdirSync(dirname(OUTPUT_PATH), { recursive: true });
    writeFileSync(OUTPUT_PATH, outputJson, "utf8");
    const fileSha256 = sha256Hex(Buffer.from(outputJson, "utf8"));

    const lock = {
      packages: {
        [PACKAGES.compositions.name]: {
          version: PACKAGES.compositions.version,
          tarball: PACKAGES.compositions.tarball,
          sha256: comp.sha256,
        },
        [PACKAGES.columns.name]: {
          version: PACKAGES.columns.version,
          tarball: PACKAGES.columns.tarball,
          sha256: cols.sha256,
        },
      },
      output: {
        path: "habito/Resources/ifct/foods.json",
        foodCount: foods.length,
        foodsSha256,
        fileSha256,
      },
    };
    writeFileSync(LOCK_PATH, JSON.stringify(lock, null, 2) + "\n", "utf8");

    validateHouseholdMeasures(byId);
    console.log(`Wrote ${foods.length} foods to habito/Resources/ifct/foods.json (sha256: ${foodsSha256.slice(0, 12)}…)`);
  } finally {
    rmSync(workDir, { recursive: true, force: true });
  }
}

const args = process.argv.slice(2);
if (args.includes("--check")) {
  checkMode();
} else if (args.length === 0) {
  await ingestMode();
} else {
  console.error("Usage: node scripts/ingest-ifct.mjs [--check]");
  process.exit(1);
}
