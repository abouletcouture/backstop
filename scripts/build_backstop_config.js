#!/usr/bin/env node
/* eslint-disable no-console */
/**
 * Build a dynamic BackstopJS config to support multiple site hosts against a single reference URL.
 *
 * Inputs (environment variables):
 * - VR_REFERENCE_URL: a full URL used as referenceUrl for all scenarios (e.g., https://dimensionexpedition.com/fr/)
 * - VR_SITES: comma-separated list of name=host pairs (e.g., "site1=site1.staging.turbo.powergo.ca,site2=site2.staging.turbo.powergo.ca")
 *
 * Behavior:
 * - If both VR_REFERENCE_URL and VR_SITES are provided, generate one scenario per site.
 * - If not provided, fall back to the static backstop.json contents (pass-through).
 */

const fs = require("fs");
const path = require("path");

const PROJECT_ROOT = path.resolve(__dirname, "..");
const BASE_CONFIG_PATH = path.resolve(PROJECT_ROOT, "backstop.json");
const OUTPUT_CONFIG_PATH = path.resolve(PROJECT_ROOT, "backstop.dynamic.json");
const SITES_MAP_PATH = path.resolve(__dirname, "sites.json");

function readJson(filePath) {
  const raw = fs.readFileSync(filePath, "utf8");
  return JSON.parse(raw);
}

function writeJson(filePath, data) {
  const json = JSON.stringify(data, null, 4);
  fs.writeFileSync(filePath, json, "utf8");
}

function parseSitesEnv(sitesEnv) {
  if (!sitesEnv || typeof sitesEnv !== "string") return [];
  return sitesEnv
    .split(",")
    .map((pair) => pair.trim())
    .filter((pair) => pair.length > 0)
    .map((pair) => {
      const [name, host] = pair.split("=").map((s) => (s || "").trim());
      if (!name || !host) {
        throw new Error(
          `Invalid site mapping "${pair}". Expected format "name=host".`
        );
      }
      return { name, host };
    });
}

function parseSiteKeys(sitesEnv) {
  if (!sitesEnv || typeof sitesEnv !== "string") return [];
  return sitesEnv
    .split(",")
    .map((key) => key.trim())
    .filter((key) => key.length > 0);
}

function parsePairsEnv(pairsEnv) {
  if (!pairsEnv || typeof pairsEnv !== "string") return [];
  return pairsEnv
    .split(",")
    .map((pair) => pair.trim())
    .filter((pair) => pair.length > 0)
    .map((pair) => {
      const [name, referenceUrl] = pair.split("=").map((s) => (s || "").trim());
      if (!name || !referenceUrl) {
        throw new Error(
          `Invalid pair "${pair}". Expected format "siteKey=https://reference..." .`
        );
      }
      return { name, referenceUrl };
    });
}

function buildScenarios(baseScenario, referenceUrl, sites) {
  const u = new URL(referenceUrl);
  const refProtocol = u.protocol; // includes trailing ':'
  const refPathAndQuery = `${u.pathname}${u.search || ""}`;

  const delay = baseScenario.delay ?? 0;
  const misMatchThreshold = baseScenario.misMatchThreshold ?? 0.1;
  const hideSelectors = Array.isArray(baseScenario.hideSelectors)
    ? baseScenario.hideSelectors
    : [];
  const removeSelectors = Array.isArray(baseScenario.removeSelectors)
    ? baseScenario.removeSelectors
    : [];

  return sites.map(({ name, host }) => {
    let protocolToUse = refProtocol;
    let hostToUse = host;

    if (typeof host === "string" && host.includes("://")) {
      try {
        const base = new URL(host);
        protocolToUse = base.protocol || protocolToUse;
        hostToUse = base.host; // hostname[:port]
      } catch {
        // ignore parsing issues; fall back to refProtocol + original host string
        hostToUse = host;
      }
    }

    const targetUrl = `${protocolToUse}//${hostToUse}${refPathAndQuery}`;
    return {
      label: `${name}-Home`,
      url: targetUrl,
      referenceUrl: referenceUrl,
      delay,
      misMatchThreshold,
      hideSelectors,
      removeSelectors,
    };
  });
}

function main() {
  const base = readJson(BASE_CONFIG_PATH);
  const sitesMap = readJson(SITES_MAP_PATH);

  const pairsEnv = process.env.VR_PAIRS || "";
  const referenceUrl = process.env.VR_REFERENCE_URL || "";
  const sitesEnv = process.env.VR_SITES || "";

  const hasLegacyPairs = typeof sitesEnv === "string" && sitesEnv.includes("=");
  const pairs = parsePairsEnv(pairsEnv);

  const baseScenario =
    Array.isArray(base.scenarios) && base.scenarios.length > 0
      ? base.scenarios[0]
      : {};

  if (pairs.length > 0) {
    // Use site=referenceUrl pairs; resolve host from hardcoded sites map
    const scenarios = pairs.map(({ name, referenceUrl: refUrl }) => {
      const host = sitesMap[name];
      if (!host) {
        throw new Error(
          `Unknown site key "${name}" in VR_PAIRS. Add it to scripts/sites.json.`
        );
      }
      return buildScenarios(baseScenario, refUrl, [{ name, host }])[0];
    });
    const dynamicConfig = { ...base, scenarios };
    writeJson(OUTPUT_CONFIG_PATH, dynamicConfig);
    console.log(
      `Generated dynamic Backstop config (pairs) with ${
        scenarios.length
      } scenarios at ${path.relative(PROJECT_ROOT, OUTPUT_CONFIG_PATH)}`
    );
    return;
  }

  if (referenceUrl && sitesEnv) {
    let sites = [];
    if (hasLegacyPairs) {
      // Backward compatibility: VR_SITES="name=host,..." provided explicitly
      sites = parseSitesEnv(sitesEnv);
    } else {
      // Preferred: site keys only; resolve to hosts using sites.json
      const keys = parseSiteKeys(sitesEnv);
      sites = keys.map((name) => {
        const host = sitesMap[name];
        if (!host) {
          throw new Error(
            `Unknown site key "${name}" in VR_SITES. Add it to scripts/sites.json or provide legacy "name=host".`
          );
        }
        return { name, host };
      });
    }
    if (sites.length > 0) {
      const scenarios = buildScenarios(baseScenario, referenceUrl, sites);
      const dynamicConfig = { ...base, scenarios };
      writeJson(OUTPUT_CONFIG_PATH, dynamicConfig);
      console.log(
        `Generated dynamic Backstop config with ${
          scenarios.length
        } scenarios at ${path.relative(PROJECT_ROOT, OUTPUT_CONFIG_PATH)}`
      );
      return;
    }
  }

  // Pass-through (no env provided) -> copy base config as dynamic
  writeJson(OUTPUT_CONFIG_PATH, base);
  console.log(
    `No VR_PAIRS / VR_REFERENCE_URL / VR_SITES provided. Using static backstop.json -> ${path.relative(
      PROJECT_ROOT,
      OUTPUT_CONFIG_PATH
    )}`
  );
}

try {
  main();
} catch (err) {
  console.error("Failed to build Backstop config:", err.message || err);
  process.exit(1);
}
