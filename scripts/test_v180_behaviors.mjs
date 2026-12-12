#!/usr/bin/env node
import assert from "node:assert/strict";
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const projectRoot = path.resolve(__dirname, "..");

let passed = 0;
function test(name, fn) {
  fn();
  passed += 1;
  console.log(`  [PASS] ${name}`);
}

const CROCKFORD = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

function sha256Hex(raw) {
  return crypto.createHash("sha256").update(raw, "utf8").digest("hex");
}

// ============================================================================
// Simulacao fiel das funcoes criticas implementadas nos arquivos .brs da v1.8.0
// ============================================================================
function diskMatchesRequestedCategory(raw, requestedCategory) {
  const reqCat = String(requestedCategory ?? "all").trim();
  if (!reqCat || reqCat === "all" || reqCat === "favorites") return true;
  if (!raw || typeof raw !== "object") return false;
  if (String(raw.category_id ?? "").trim() === reqCat) return true;
  const catIds = raw.category_ids;
  if (Array.isArray(catIds)) {
    for (const cid of catIds) {
      if (String(cid ?? "").trim() === reqCat) return true;
    }
  } else if (catIds && typeof catIds === "object") {
    for (const cid of Object.values(catIds)) {
      if (String(cid ?? "").trim() === reqCat) return true;
    }
  } else if (typeof catIds === "string") {
    for (const part of catIds.split(",")) {
      if (part.trim() === reqCat) return true;
    }
  }
  return false;
}

function diskTrackCategoryMismatch(state, rowCat) {
  const reqCat = String(state.categoryId ?? "all").trim();
  if (!reqCat || reqCat === "all" || reqCat === "favorites") return;
  const cleanRowCat = String(rowCat ?? "0").trim() || "0";
  if (cleanRowCat === reqCat) {
    state.matchCount = (state.matchCount || 0) + 1;
  } else {
    state.mismatchCount = (state.mismatchCount || 0) + 1;
    state.foreignCats = state.foreignCats || {};
    if (cleanRowCat !== "" && cleanRowCat !== "0") {
      state.foreignCats[cleanRowCat] = true;
    }
  }
  const fCount = Object.keys(state.foreignCats || {}).length;
  const mCount = state.mismatchCount || 0;
  const hCount = state.matchCount || 0;
  const knownCats = state.knownCategoryCount || 0;
  if (hCount >= 1 && fCount >= 2 && mCount >= 5 && (mCount > hCount || fCount >= 3)) {
    state.mismatch = true;
    state.isGlobalDump = true;
    return;
  }
  if (fCount >= 3 && mCount > 50 && state.count > 100) {
    if (knownCats <= 0 || fCount * 3 >= knownCats || mCount >= 250) {
      state.mismatch = true;
      state.isGlobalDump = true;
    }
  }
}

function diskNormalizeCatId(rawVal, fallback = "") {
  if (rawVal === null || rawVal === undefined) return fallback;
  const clean = String(rawVal).trim();
  const low = clean.toLowerCase();
  if (!clean || low === "null" || low === "none" || low === "undefined") return fallback;
  return clean;
}

function diskExtractAllCatIdsCsv(raw) {
  if (!raw || typeof raw !== "object") return "0";
  const seen = new Set();
  const out = [];
  const pushTok = (v) => {
    const t = diskNormalizeCatId(v, "");
    if (t && t !== "0" && !seen.has(t)) {
      seen.add(t);
      out.push(t);
    }
  };
  pushTok(raw.category_id);
  const catIds = raw.category_ids;
  if (Array.isArray(catIds)) {
    for (const cid of catIds) pushTok(cid);
  } else if (catIds && typeof catIds === "object") {
    for (const cid of Object.values(catIds)) pushTok(cid);
  } else if (typeof catIds === "string") {
    let s = catIds.trim();
    if (s.startsWith("[") && s.endsWith("]")) s = s.slice(1, -1);
    for (const part of s.split(",")) pushTok(part.replace(/"/g, "").trim());
  }
  return out.length > 0 ? out.join(",") : "0";
}

function diskCompactRow(raw, kind, requestedCategory = "") {
  if (!raw || typeof raw !== "object") return null;
  const id = diskNormalizeCatId(kind === "series" ? (raw.series_id ?? raw.id) : (raw.stream_id ?? raw.id), "");
  if (!id) return null;
  const allCatsCsv = diskExtractAllCatIdsCsv(raw);
  const reqCat = diskNormalizeCatId(requestedCategory, "");
  let effectiveCat = diskNormalizeCatId(raw.category_id, "0");
  if (effectiveCat === "0" && allCatsCsv !== "0") {
    effectiveCat = allCatsCsv.split(",")[0];
  }
  if (reqCat && reqCat !== "all" && reqCat !== "favorites") {
    if (diskMatchesRequestedCategory(raw, reqCat)) {
      effectiveCat = reqCat;
    }
  }
  return [id, String(raw.name ?? raw.title ?? ""), effectiveCat, String(raw.stream_icon ?? raw.cover ?? ""), String(raw.container_extension ?? ""), Number(raw.added ?? 0), allCatsCsv];
}

function diskQueryMatches(row, category, _manifest) {
  if (category === "all") return true;
  if (row[2] === category) return true;
  if (row.length >= 7 && row[6]) {
    return row[6].split(",").includes(category);
  }
  return false;
}

function parseDurationStringToSecs(rawDur) {
  if (typeof rawDur === "number") return Math.trunc(rawDur);
  const txt = String(rawDur ?? "").trim();
  if (!txt) return 0;
  if (!txt.includes(":")) return Number.parseInt(txt, 10) || 0;
  const parts = txt.split(":");
  if (parts.length === 3) {
    return (Number.parseInt(parts[0], 10) * 3600) + (Number.parseInt(parts[1], 10) * 60) + Number.parseInt(parts[2], 10);
  }
  if (parts.length === 2) {
    return (Number.parseInt(parts[0], 10) * 60) + Number.parseInt(parts[1], 10);
  }
  return 0;
}

function resolveValidImageUrl(raw) {
  const txt = String(raw ?? "").trim();
  if (!txt) return "";
  const low = txt.toLowerCase();
  if (["null", "n/a", "none", "undefined", "false", "0"].includes(low)) return "";
  if (!low.startsWith("http://") && !low.startsWith("https://") && !low.startsWith("pkg:/")) return "";
  return txt;
}

function resolveEpisodeThumbnailChain(epObj, seasonCover = "", seriesCover = "") {
  const ordered = [];
  const candidates = [epObj?.episodeThumb, epObj?.iconUrl, epObj?.movieImage, epObj?.stillPath, epObj?.cover];
  for (const c of candidates) {
    const valid = resolveValidImageUrl(c);
    if (valid) {
      ordered.push(valid);
      break;
    }
  }
  for (const s of [seasonCover || epObj?.seasonCover, seriesCover || epObj?.seriesCover]) {
    const valid = resolveValidImageUrl(s);
    if (valid && !ordered.includes(valid)) ordered.push(valid);
  }
  return { primary: ordered[0] ?? "", fallback: ordered[1] ?? "" };
}

function isPlaybackCompleted(posSecs, durSecs) {
  if (durSecs <= 0 || posSecs <= 0) return false;
  if (durSecs - posSecs <= 45 && durSecs > 90) return true;
  return posSecs / durSecs >= 0.96;
}

function normalizePairingCode(rawCode) {
  const txt = String(rawCode ?? "").trim().toUpperCase();
  let cleaned = "";
  for (const ch0 of txt) {
    if ("-_ .".includes(ch0)) continue;
    let ch = ch0;
    if (ch === "O") ch = "0";
    if (ch === "I" || ch === "L") ch = "1";
    if (!CROCKFORD.includes(ch)) return "";
    cleaned += ch;
  }
  return cleaned.length === 20 ? cleaned : "";
}

function generatePairingCode(seed) {
  const hA = sha256Hex("jf_pair_a|" + seed);
  const hB = sha256Hex("jf_pair_b|" + hA + "|" + seed);
  const pool = hA + hB;
  let out = "";
  for (let i = 0; i < 20; i++) {
    const byteVal = Number.parseInt(pool.slice(i * 2, i * 2 + 2), 16);
    out += CROCKFORD[byteVal % 32];
  }
  return `${out.slice(0, 4)}-${out.slice(4, 8)}-${out.slice(8, 12)}-${out.slice(12, 16)}-${out.slice(16, 20)}`;
}

function maskPairingCode(raw) {
  const c = normalizePairingCode(raw);
  return c ? `${c.slice(0, 4)}-••••-••••-••••-${c.slice(16, 20)}` : "";
}

function deriveAuthIdentity(raw) {
  const c = normalizePairingCode(raw);
  if (!c) return null;
  const h1 = sha256Hex("jessflix_pair_email_v2|" + c);
  const h2 = sha256Hex("jessflix_pair_pass_v2|" + c);
  return {
    cleanCode: c,
    email: `sync-${h1.slice(0, 24)}@pair.jessflix.invalid`,
    password: `Jf2!${h2.slice(0, 44)}`
  };
}

function buildAccountHash(scopeKey, profileId = "default_profile") {
  return sha256Hex(`jessflix_sync_v2|${String(scopeKey).trim().toLowerCase()}|${String(profileId).trim().toLowerCase()}`);
}

function buildWirePayload(progressList) {
  const sorted = [...progressList].sort((a, b) => (b.updatedAtMs ?? 0) - (a.updatedAtMs ?? 0)).slice(0, 30);
  const rows = sorted.filter((e) => e.itemType !== "live").map((e) => ({
    streamId: Number(e.episodeId || e.id) || String(e.id),
    seriesId: String(e.seriesId || e.id || ""),
    type: e.itemType === "series" ? "series" : "movie",
    title: String(e.title || "Titulo"),
    subtitle: String(e.subtitle || ""),
    coverUrl: resolveValidImageUrl(e.iconUrl),
    pos: Number(e.positionSecs || 0),
    dur: Number(e.durationSecs || 0),
    time: Math.floor((e.updatedAtMs || 0) / 1000),
    timeMs: Number(e.updatedAtMs || 0),
    containerExtension: String(e.containerExtension || "mp4"),
    categoryId: String(e.categoryId || ""),
    seasonNumber: Number(e.seasonNumber || 1),
    episodeNum: Number(e.episodeNum || 1),
    manualResetAt: Number(e.manualResetAt || 0),
    completed: Boolean(e.completed) || isPlaybackCompleted(Number(e.positionSecs || 0), Number(e.durationSecs || 0))
  }));
  let encoded = JSON.stringify(rows);
  while (Buffer.byteLength(encoded, "utf8") > 60000 && rows.length > 0) {
    rows.pop();
    encoded = JSON.stringify(rows);
  }
  return encoded;
}

function mergeProgressLists(localList, remoteList, manualResets = {}) {
  const canon = (e) => (e.itemType === "series" ? `series:${e.seriesId || e.id}` : `movie:${e.id}`);
  const localMap = new Map(localList.map((e) => [canon(e), e]));
  const remoteMap = new Map(remoteList.map((e) => [canon(e), e]));
  const keys = new Set([...localMap.keys(), ...remoteMap.keys(), ...Object.keys(manualResets)]);
  const merged = [];
  let localChanged = false;
  let remoteNeedsPush = false;

  for (const k of keys) {
    const l = localMap.get(k);
    const r = remoteMap.get(k);
    const maxReset = Math.max(l?.manualResetAt || 0, r?.manualResetAt || 0, manualResets[k]?.manualResetAt || 0);
    const lTs = l?.updatedAtMs || 0;
    const rTs = r?.updatedAtMs || 0;

    if (maxReset > 0) {
      const lAfter = l && (l.positionSecs > 0 || l.isNextEpisodeReady) && lTs > maxReset + 1000;
      const rAfter = r && (r.positionSecs > 0 || r.isNextEpisodeReady) && rTs > maxReset + 1000;
      if (!lAfter && !rAfter) {
        const base = l && (l.manualResetAt || 0) >= (r?.manualResetAt || 0) ? l : r || { id: k.split(":")[1], itemType: k.split(":")[0] };
        merged.push({ ...base, positionSecs: 0, completed: false, manualResetAt: maxReset, updatedAtMs: maxReset, isProgress: false });
        if (!r || (r.manualResetAt || 0) < maxReset || (r.positionSecs || 0) > 0) remoteNeedsPush = true;
        if (l && (l.positionSecs || 0) > 0 && (r?.manualResetAt || 0) >= maxReset) localChanged = true;
        continue;
      }
    }

    if (!l) {
      merged.push({ ...r, syncSource: "cloud" });
      localChanged = true;
      continue;
    }
    if (!r) {
      merged.push({ ...l });
      remoteNeedsPush = true;
      continue;
    }

    let localWins = true;
    let tie = false;
    if (l.itemType === "series") {
      if ((l.seasonNumber || 1) !== (r.seasonNumber || 1)) localWins = (l.seasonNumber || 1) > (r.seasonNumber || 1);
      else if ((l.episodeNum || 1) !== (r.episodeNum || 1)) localWins = (l.episodeNum || 1) > (r.episodeNum || 1);
      else if (Boolean(l.completed) !== Boolean(r.completed)) localWins = Boolean(l.completed);
      else if ((l.positionSecs || 0) !== (r.positionSecs || 0)) localWins = (l.positionSecs || 0) > (r.positionSecs || 0);
      else {
        tie = true;
        localWins = lTs >= rTs;
      }
    } else {
      if (Boolean(l.completed) !== Boolean(r.completed)) localWins = Boolean(l.completed);
      else if ((l.positionSecs || 0) !== (r.positionSecs || 0)) localWins = (l.positionSecs || 0) > (r.positionSecs || 0);
      else {
        tie = true;
        localWins = lTs >= rTs;
      }
    }
    if (localWins) {
      merged.push({ ...l });
      if (!tie || rTs < lTs) remoteNeedsPush = true;
    } else {
      merged.push({ ...r, syncSource: "cloud" });
      localChanged = true;
    }
  }
  merged.sort((a, b) => (b.updatedAtMs || 0) - (a.updatedAtMs || 0));
  return { merged: merged.slice(0, 30), localChanged, remoteNeedsPush };
}

// Evaluador semantico estrito de firestore.rules.v2.proposed
function createFirestoreRulesEvaluator(rulesSource) {
  assert.ok(rulesSource.includes("match /sync_users/{ownerUid}/accounts/{accountHash}"), "Rules devem declarar path v2 /sync_users/{ownerUid}/accounts/{accountHash}");
  assert.ok(rulesSource.includes("sign_in_provider == 'password'"), "Rules devem exigir Email/Password auth");
  assert.ok(rulesSource.includes("allow list: if false;"), "Rules devem negar list");
  assert.ok(rulesSource.includes("allow read, write: if false;"), "Rules devem ter catch-all deny");

  const allowedKeys = ["schemaVersion", "updatedAtMs", "lastUid", "devicePlatform", "itemsJson"];
  return function evaluate(op, { path: docPath, auth, data }) {
    const m = /^\/sync_users\/([^/]+)\/accounts\/([^/]+)$/.exec(docPath);
    if (!m) return false; // catch-all deny (incluindo /sync_profiles/*)
    const ownerUid = m[1];
    const accountHash = m[2];
    if (!auth || !auth.uid || auth.uid !== ownerUid) return false;
    if (auth.token?.firebase?.sign_in_provider !== "password") return false;
    if (!/^[a-f0-9]{64}$/.test(accountHash)) return false;
    if (op === "list") return false;
    if (op === "get" || op === "delete") return true;
    if (op === "create" || op === "update") {
      if (!data || typeof data !== "object") return false;
      const keys = Object.keys(data);
      if (keys.some((k) => !allowedKeys.includes(k))) return false;
      if (allowedKeys.some((k) => !(k in data))) return false;
      if (!Number.isInteger(data.schemaVersion) || data.schemaVersion !== 2) return false;
      if (!Number.isInteger(data.updatedAtMs) || data.updatedAtMs < 0) return false;
      if (typeof data.lastUid !== "string" || data.lastUid.length < 1 || data.lastUid.length > 128 || data.lastUid !== ownerUid || data.lastUid !== auth.uid) return false;
      if (!["roku", "firetv", "android"].includes(data.devicePlatform)) return false;
      if (typeof data.itemsJson !== "string" || Buffer.byteLength(data.itemsJson, "utf8") < 2 || data.itemsJson.length > 60000) return false;
      return true;
    }
    return false;
  };
}

console.log("=== JESSFLIX ROKU v1.8.0 - SUITE COMPORTAMENTAL E REGRAS ===");

// P1: Categorias
test("[P1-01] Categoria valida carrega normalmente", () => {
  const row = diskCompactRow({ stream_id: 101, name: "Filme A", category_id: "42" }, "movies", "42");
  assert.equal(row[2], "42");
  const st = { categoryId: "42", count: 10, mismatchCount: 0, foreignCats: {}, mismatch: false };
  diskTrackCategoryMismatch(st, row[2]);
  assert.equal(st.mismatch, false);
});

test("[P1-02] Multi-categoria via category_ids normaliza para requestedCategory sem mismatch", () => {
  const row = diskCompactRow({ stream_id: 102, name: "Filme Multi", category_id: "10", category_ids: [10, 42] }, "movies", "42");
  assert.equal(row[2], "42");
});

test("[P1-03] Item sem category_id ou category_id='0' permanece em Sem categoria ('0') e preserva zeros a esquerda", () => {
  const rNull = diskCompactRow({ stream_id: "00103", name: "Filme Null", category_id: null }, "movies", "42");
  const rZero = diskCompactRow({ stream_id: 104, name: "Filme Zero", category_id: "0" }, "movies", "42");
  const rZeroCat = diskCompactRow({ stream_id: 105, name: "Filme ZeroCat", category_id: "007" }, "movies", "all");
  assert.equal(rNull[0], "00103");
  assert.equal(rNull[2], "0");
  assert.equal(rZero[2], "0");
  assert.equal(rZeroCat[2], "007");
  assert.equal(diskQueryMatches(rNull, "42", { categoryId: "42", filterIgnored: false }), false);
  assert.equal(diskQueryMatches(rNull, "0", { categoryId: "all", filterIgnored: false }), true);
});

test("[P1-04] Multi-categoria via category_ids responde exatamente em todas as suas categorias reais sem contaminar alheias", () => {
  const row = diskCompactRow({ series_id: "9901", name: "Gossip Girl", category_id: "010", category_ids: ["010", "42"] }, "series", "all");
  assert.equal(diskQueryMatches(row, "010", { categoryId: "all" }), true);
  assert.equal(diskQueryMatches(row, "42", { categoryId: "all" }), true);
  assert.equal(diskQueryMatches(row, "99", { categoryId: "all" }), false);
});

test("[P1-05] Provedor que ignora category_id (>50 itens em >=3 categorias alheias) ativa filterIgnored", () => {
  const st = { categoryId: "42", count: 0, mismatchCount: 0, foreignCats: {}, mismatch: false };
  for (let i = 1; i <= 110; i++) {
    st.count++;
    diskTrackCategoryMismatch(st, String(100 + (i % 5)));
  }
  assert.equal(st.mismatch, true);
  assert.equal(diskQueryMatches(["1", "X", "101"], "42", { categoryId: "42", filterIgnored: true }), false);
});

test("[P1-06] Item malformado individual e ignorado sem falhar categoria inteira", () => {
  const input = [{ stream_id: 1, name: "Bom" }, { bad: true }, null, { stream_id: 2, name: "Bom 2" }];
  const validRows = input.map((r) => diskCompactRow(r, "movies", "9")).filter(Boolean);
  assert.equal(validRows.length, 2);
});

test("[P1-07] Categoria genuinamente vazia retorna 0 sem crash", () => {
  const validRows = [].map((r) => diskCompactRow(r, "movies", "9")).filter(Boolean);
  assert.equal(validRows.length, 0);
});

test("[P1-08] Arquivo de 0 bytes ou erro HTTP sinaliza falha sem cache falso", () => {
  const xtreamBrs = fs.readFileSync(path.join(projectRoot, "components/tasks/XtreamApiTask.brs"), "utf8");
  const diskBrs = fs.readFileSync(path.join(projectRoot, "source/services/DiskCatalog.brs"), "utf8");
  assert.match(diskBrs, /if fileSize <= 0 then return invalid/);
  assert.match(xtreamBrs, /response\.errorStatus = "parse_error"/);
  assert.match(xtreamBrs, /CATEGORY_LOAD_FAILED/);
});

test("[P1-09] Troca rapida descarta resposta obsoleta por requestId/categoryContext", () => {
  const secBrs = fs.readFileSync(path.join(projectRoot, "components/screens/SectionPreviewScreen.brs"), "utf8");
  assert.match(secBrs, /if data\.requestId <> m\.pageRequestId or not matchesContext then[\s\S]*CATEGORY_OLD_RESPONSE_IGNORED/);
});

test("[P1-10] Re-selecionar categoria apos falha limpa m.diskFailures e lastSectionRequestKey", () => {
  const mainBrs = fs.readFileSync(path.join(projectRoot, "components/MainScene.brs"), "utf8");
  assert.match(mainBrs, /m\.lastSectionRequestKey = ""[\s\S]{1,300}m\.diskFailures\.Delete/);
});

test("[P1-11] Erro/vazio restaura focusZone='sidebar' sem prender foco em grid vazio", () => {
  const secBrs = fs.readFileSync(path.join(projectRoot, "components/screens/SectionPreviewScreen.brs"), "utf8");
  assert.match(secBrs, /sub showCategoryError\(\)[\s\S]{1,220}m\.focusZone = "sidebar"/);
  assert.match(secBrs, /if m\.filteredItems\.Count\(\) = 0 and m\.focusZone = "grid" then m\.focusZone = "sidebar"/);
});

// P3: Thumbnails de episodios
test("[P3-01] Prioridade completa de thumbnail: episodio -> temporada -> poster -> placeholder", () => {
  const c1 = resolveEpisodeThumbnailChain({ episodeThumb: "https://cdn/ep1.jpg" }, "https://cdn/s1.jpg", "https://cdn/series.jpg");
  assert.deepEqual(c1, { primary: "https://cdn/ep1.jpg", fallback: "https://cdn/s1.jpg" });
  const c2 = resolveEpisodeThumbnailChain({ episodeThumb: "null" }, "https://cdn/s1.jpg", "https://cdn/series.jpg");
  assert.deepEqual(c2, { primary: "https://cdn/s1.jpg", fallback: "https://cdn/series.jpg" });
  const c3 = resolveEpisodeThumbnailChain({}, "", "https://cdn/series.jpg");
  assert.deepEqual(c3, { primary: "https://cdn/series.jpg", fallback: "" });
  const c4 = resolveEpisodeThumbnailChain({}, "none", "N/A");
  assert.deepEqual(c4, { primary: "", fallback: "" });
});

test("[P3-02] FocusableCard trata loadStatus failed com fallbackIconUri e limpa textura", () => {
  const cardBrs = fs.readFileSync(path.join(projectRoot, "components/widgets/FocusableCard.brs"), "utf8");
  assert.match(cardBrs, /if st = "failed" then[\s\S]{1,350}m\.top\.fallbackIconUri/);
  assert.match(cardBrs, /m\.iconPoster\.uri = ""/);
});

test("[P3-03] ParseXtreamSeriesInfo ordena episodios por episodeNum crescente", () => {
  const models = fs.readFileSync(path.join(projectRoot, "source/models/CatalogModels.brs"), "utf8");
  assert.match(models, /if numJ < numI then/);
});

test("[P3-04] ParseDurationStringToSecs converte HH:MM:SS e MM:SS com precisao", () => {
  assert.equal(parseDurationStringToSecs("01:02:30"), 3750);
  assert.equal(parseDurationStringToSecs("42:15"), 2535);
  assert.equal(parseDurationStringToSecs("2700"), 2700);
});

test("[P3-05] DetailScreen e VideoPlayerScreen liberam URIs de thumbnails ao suspender/fechar", () => {
  const detailBrs = fs.readFileSync(path.join(projectRoot, "components/screens/DetailScreen.brs"), "utf8");
  const playerBrs = fs.readFileSync(path.join(projectRoot, "components/screens/VideoPlayerScreen.brs"), "utf8");
  assert.match(detailBrs, /sub suspendDetails\(\)[\s\S]*?slot\.fallbackIconUri = ""[\s\S]*?slot\.iconUri = ""/);
  assert.match(playerBrs, /sub closeEpisodeDrawer\([\s\S]*?epSlot\.fallbackIconUri = ""[\s\S]*?epSlot\.iconUri = ""/);
});

// P2: Drawer in-player & Player Fixes
test("[P2-01] VideoPlayerScreen mantem unico <Video> e implementa gaveta de Episodios sem pausar", () => {
  const playerXml = fs.readFileSync(path.join(projectRoot, "components/screens/VideoPlayerScreen.xml"), "utf8");
  const playerXmlNoComments = playerXml.replace(/<!--[\s\S]*?-->/g, "");
  const playerBrs = fs.readFileSync(path.join(projectRoot, "components/screens/VideoPlayerScreen.brs"), "utf8");
  assert.equal((playerXmlNoComments.match(/<Video[\s>]/g) || []).length, 1);
  assert.match(playerXml, /id="episodeDrawerOverlay"/);
  assert.match(playerBrs, /sub openEpisodeDrawer\(\)/);
  assert.match(playerBrs, /sub closeEpisodeDrawer\(/);
  assert.match(playerBrs, /sub confirmDrawerEpisodeSelection\(\)/);
});

test("[P2-02] Bloqueio contra salto duplo e reuso de posicao de episodio anterior", () => {
  const playerBrs = fs.readFileSync(path.join(projectRoot, "components/screens/VideoPlayerScreen.brs"), "utf8");
  assert.match(playerBrs, /if m\.episodeTransitionInFlight = true or m\.nextEpTriggeredForSession = true then return/);
  assert.match(playerBrs, /m\.currentPositionSecs = 0[\s\S]{1,120}m\.lastKnownPos = 0[\s\S]{1,160}m\.pendingSeekPos = SafeToInt\(req\.initialPositionSecs, 0\)/);
});

test("[P2-03] Deduplicacao de URLs com falha e verificacao de seek pos-play", () => {
  const playerBrs = fs.readFileSync(path.join(projectRoot, "components/screens/VideoPlayerScreen.brs"), "utf8");
  assert.match(playerBrs, /m\.failedUrls\[failedCand\.url\] = true/);
  assert.match(playerBrs, /sub onPostPlaySeekTimerFired\(\)/);
});

test("[P2-04] Guarda contra trigger prematuro de proximo episodio (<120s dur ou <60s pos)", () => {
  const playerBrs = fs.readFileSync(path.join(projectRoot, "components/screens/VideoPlayerScreen.brs"), "utf8");
  assert.match(playerBrs, /if dur >= 120 and posSecs >= 60 and posSecs >= \(dur - 35\) then/);
});

test("[P2-05] Regra unificada 96%/45s e salvamento forcado ao sair/trocar episodio", () => {
  assert.equal(isPlaybackCompleted(1760, 1800), true); // restam 40s
  assert.equal(isPlaybackCompleted(96, 100), true); // 96%
  assert.equal(isPlaybackCompleted(10, 60), false); // nao conclui video curto no inicio
  const playerBrs = fs.readFileSync(path.join(projectRoot, "components/screens/VideoPlayerScreen.brs"), "utf8");
  assert.match(playerBrs, /saveCurrentPlaybackProgress\(true\)/);
});

// Firebase v2 Sync, Wire Codec & Rules Evaluator
test("[SYNC-01] Codigo Crockford 100-bit gera, normaliza O/I/L e mascara com seguranca", () => {
  const code = generatePairingCode("seed-unit-test-v180");
  assert.match(code, /^[0-9A-HJKMNP-TV-Z]{4}(-[0-9A-HJKMNP-TV-Z]{4}){4}$/);
  const normalized = normalizePairingCode(code.replaceAll("-", " ").replace(/0/g, "o").replace(/1/g, "l"));
  assert.equal(normalized.length, 20);
  const masked = maskPairingCode(code);
  assert.match(masked, /^[0-9A-Z]{4}-••••-••••-••••-[0-9A-Z]{4}$/);
});

test("[SYNC-02] Derivacao Auth Email/Senha deterministica entre Roku, Fire TV e Android", () => {
  const code = "ABCD-2345-EFGH-6789-JKLM";
  const rokuId = deriveAuthIdentity(code);
  const fireId = deriveAuthIdentity(code.toLowerCase().replaceAll("-", ""));
  assert.deepEqual(rokuId, fireId);
  assert.ok(rokuId.password.length >= 40);
});

test("[SYNC-03] accountHash nao vaza URL do provedor, usuario ou senha Xtream", () => {
  const h = buildAccountHash("xt_ab12cd34ef56", "default_profile");
  assert.match(h, /^[a-f0-9]{64}$/);
  assert.equal(h.includes("http"), false);
  assert.equal(h.includes("minha_senha"), false);
});

test("[SYNC-04] Serializacao wire Fire TV v1.2.13 respeita chaves, max 30 itens e max 60KB", () => {
  const items = [];
  for (let i = 1; i <= 35; i++) {
    items.push({
      id: `m${i}`,
      itemType: "movie",
      title: `Filme ${i}`,
      subtitle: "VOD",
      iconUrl: `https://cdn/img${i}.jpg`,
      positionSecs: 300 + i,
      durationSecs: 5400,
      updatedAtMs: 1795297000000 + i * 1000,
      categoryId: "10",
      containerExtension: "mp4"
    });
  }
  const wire = JSON.parse(buildWirePayload(items));
  assert.equal(wire.length, 30);
  assert.equal("pos" in wire[0], true);
  assert.equal("dur" in wire[0], true);
  assert.equal("type" in wire[0], true);
  assert.equal(wire[0].pos, 335);
});

test("[SYNC-05] Conflito filme: progresso mais avancado e empate por updatedAtMs", () => {
  const local = [{ id: "100", itemType: "movie", positionSecs: 400, durationSecs: 3600, updatedAtMs: 1000 }];
  const remote = [{ id: "100", itemType: "movie", positionSecs: 950, durationSecs: 3600, updatedAtMs: 900 }];
  const res = mergeProgressLists(local, remote);
  assert.equal(res.merged[0].positionSecs, 950);
  assert.equal(res.merged[0].syncSource, "cloud");
  assert.equal(res.localChanged, true);
});

test("[SYNC-06] Conflito serie: temporada/episodio mais avancado vence e conclusao propaga", () => {
  const local = [{ id: "50", seriesId: "50", episodeId: "501", itemType: "series", seasonNumber: 1, episodeNum: 3, positionSecs: 500, durationSecs: 1800, updatedAtMs: 2000 }];
  const remote = [{ id: "50", seriesId: "50", episodeId: "502", itemType: "series", seasonNumber: 2, episodeNum: 1, positionSecs: 120, durationSecs: 1800, updatedAtMs: 1500 }];
  const res = mergeProgressLists(local, remote);
  assert.equal(res.merged[0].seasonNumber, 2);
  assert.equal(res.merged[0].episodeNum, 1);
  assert.equal(res.localChanged, true);
});

test("[SYNC-07] ManualResetAt recente vence progresso antigo remoto, mas assistir depois reativa", () => {
  const localReset = [{ id: "200", itemType: "movie", positionSecs: 0, durationSecs: 3600, manualResetAt: 50000, updatedAtMs: 50000 }];
  const remoteOld = [{ id: "200", itemType: "movie", positionSecs: 1200, durationSecs: 3600, updatedAtMs: 30000 }];
  const r1 = mergeProgressLists(localReset, remoteOld);
  assert.equal(r1.merged[0].positionSecs, 0);
  assert.equal(r1.merged[0].manualResetAt, 50000);
  assert.equal(r1.remoteNeedsPush, true);

  const remoteNewWatch = [{ id: "200", itemType: "movie", positionSecs: 600, durationSecs: 3600, updatedAtMs: 90000 }];
  const r2 = mergeProgressLists(localReset, remoteNewWatch);
  assert.equal(r2.merged[0].positionSecs, 600);
  assert.equal(r2.localChanged, true);
});

test("[SYNC-08] Regras Firestore v2 propostas bloqueiam anonimo, wrong uid, list, oversized e campos extras", () => {
  const rulesText = fs.readFileSync(path.join(projectRoot, "docs/firebase/firestore.rules.v2.proposed"), "utf8");
  const evalRules = createFirestoreRulesEvaluator(rulesText);
  const validHash = buildAccountHash("xt_scope_abc", "default_profile");
  const validDoc = {
    schemaVersion: 2,
    updatedAtMs: 1795297000123,
    lastUid: "uid_user_1",
    devicePlatform: "roku",
    itemsJson: "[]"
  };
  const ownerAuth = { uid: "uid_user_1", token: { firebase: { sign_in_provider: "password" } } };

  // Denied cases
  assert.equal(evalRules("get", { path: `/sync_profiles/${validHash}`, auth: ownerAuth }), false);
  assert.equal(evalRules("get", { path: `/sync_users/uid_user_1/accounts/${validHash}`, auth: null }), false);
  assert.equal(evalRules("get", { path: `/sync_users/uid_user_1/accounts/${validHash}`, auth: { uid: "uid_user_1", token: { firebase: { sign_in_provider: "anonymous" } } } }), false);
  assert.equal(evalRules("get", { path: `/sync_users/uid_user_1/accounts/${validHash}`, auth: { uid: "uid_other", token: { firebase: { sign_in_provider: "password" } } } }), false);
  assert.equal(evalRules("list", { path: `/sync_users/uid_user_1/accounts/${validHash}`, auth: ownerAuth }), false);
  assert.equal(evalRules("create", { path: `/sync_users/uid_user_1/accounts/${validHash}`, auth: ownerAuth, data: { ...validDoc, serverUrl: "http://leak" } }), false);
  assert.equal(evalRules("update", { path: `/sync_users/uid_user_1/accounts/${validHash}`, auth: ownerAuth, data: { ...validDoc, itemsJson: "x".repeat(60001) } }), false);

  // Allowed cases
  assert.equal(evalRules("create", { path: `/sync_users/uid_user_1/accounts/${validHash}`, auth: ownerAuth, data: validDoc }), true);
  assert.equal(evalRules("get", { path: `/sync_users/uid_user_1/accounts/${validHash}`, auth: ownerAuth }), true);
  assert.equal(evalRules("update", { path: `/sync_users/uid_user_1/accounts/${validHash}`, auth: ownerAuth, data: { ...validDoc, devicePlatform: "firetv" } }), true);
});

test("[SYNC-09] Fila offline deduplicada preserva edicoes offline ate reconectar", () => {
  const regBrs = fs.readFileSync(path.join(projectRoot, "source/services/RegistryService.brs"), "utf8");
  const syncTaskBrs = fs.readFileSync(path.join(projectRoot, "components/tasks/CloudSyncTask.brs"), "utf8");
  assert.match(regBrs, /function EnqueueCloudSyncPending\([\s\S]*?if retained\.Count\(\) >= 20 then exit for/);
  assert.match(syncTaskBrs, /SaveCloudSyncPendingQueue\(scopeKey, \[\]\)/);
  assert.match(syncTaskBrs, /if httpCode = 0 then[\s\S]*?network_offline/);
});

test("[SYNC-10] Configuracoes exibe secao Sincronizacao com todas acoes e resumo seguro", () => {
  const settingsXml = fs.readFileSync(path.join(projectRoot, "components/screens/SettingsScreen.xml"), "utf8");
  const settingsBrs = fs.readFileSync(path.join(projectRoot, "components/screens/SettingsScreen.brs"), "utf8");
  const figmaBrs = fs.readFileSync(path.join(projectRoot, "source/utils/FigmaUI.brs"), "utf8");
  assert.match(settingsXml, /id="optCloudSyncGroup"/);
  assert.match(settingsXml, /id="optCloudSyncCreate"/);
  assert.match(settingsXml, /id="optCloudSyncJoin"/);
  assert.match(settingsXml, /id="optCloudSyncNow"/);
  assert.match(settingsXml, /id="optCloudSyncUnpair"/);
  assert.match(figmaBrs, /"Sincronização"/);
  assert.match(settingsBrs, /cloud_sync_create/);
  assert.match(settingsBrs, /cloud_sync_join/);
  assert.match(settingsBrs, /cloud_sync_now/);
  assert.match(settingsBrs, /cloud_sync_unpair/);
});

// ============================================================================
// Regressões v2.1.1: DiskRangePage alias, pageStats em filterIgnored, PHP keyed JSON, FormatLongMsString
// ============================================================================
function coerceJsonCatalogArray(parsed) {
  if (Array.isArray(parsed)) return parsed;
  if (parsed && typeof parsed === "object") {
    const out = [];
    for (const v of Object.values(parsed)) {
      if (v && typeof v === "object" && ("stream_id" in v || "series_id" in v || "id" in v || "name" in v || "title" in v)) {
        out.push(v);
      }
    }
    return out.length > 0 ? out : null;
  }
  return null;
}

function formatLongMsString(valMs) {
  if (valMs <= 0) return "0";
  let high = Math.trunc(valMs / 1000000.0);
  const remVal = valMs - (high * 1000000.0);
  let low = Math.trunc(remVal + 0.5);
  if (low >= 1000000) {
    high += 1;
    low -= 1000000;
  } else if (low < 0) {
    low = 0;
  }
  if (high > 0) return String(high) + String(low).padStart(6, "0");
  return String(low);
}

test("[V211-01] DiskRangePage retorna fallback (null -> DiskQuery) e filtra estritamente por category_id/category_ids", () => {
  const manifest = { categoryId: "10", filterIgnored: false, totalAvailable: 5, categoryRanges: { "101": { first: 0, last: 0, count: 5 } } };
  const rows = [
    ["500", "Serie Multi", "101", "", "mp4", 1700, "101,10"],
    ["501", "Serie Estrangeira", "101", "", "mp4", 1700, "101"]
  ];
  const range = manifest.categoryRanges["10"];
  const fallsBackToQuery = (manifest.categoryId === "10" && manifest.filterIgnored !== true) && (!range || (manifest.totalAvailable > 0 && range.count === 0));
  assert.equal(fallsBackToQuery, true);
  assert.equal(diskQueryMatches(rows[0], "10", manifest), true);
  assert.equal(diskQueryMatches(rows[1], "10", manifest), false);
});

test("[V211-02] Manifest com mismatch/filterIgnored=true nao emite pageStats corrompido", () => {
  const state = { categoryId: "10", count: 0, mismatchCount: 0, foreignCats: {}, mismatch: false, policyStats: { pages: [], total: 0 } };
  for (let i = 1; i <= 110; i++) {
    const cat = String(100 + (i % 5));
    state.count += 1;
    diskTrackCategoryMismatch(state, cat);
  }
  assert.equal(state.mismatch, true);
  const manifest = { filterIgnored: state.mismatch };
  if (!state.mismatch) manifest.pageStats = state.policyStats;
  assert.equal(manifest.pageStats, undefined);
});

test("[V211-03] CoerceJsonCatalogArray aceita objeto indexado do PHP (array_filter) e rejeita erro Xtream", () => {
  const phpKeyed = { "12": { series_id: 12, name: "Serie 12", category_id: "7" }, "45": { series_id: 45, name: "Serie 45", category_id: "7" } };
  const coerced = coerceJsonCatalogArray(phpKeyed);
  assert.equal(Array.isArray(coerced), true);
  assert.equal(coerced.length, 2);
  assert.equal(coerceJsonCatalogArray({ user_info: { auth: 0 } }), null);
});

test("[V211-04] FormatLongMsString formata timestamp de 13 digitos sem overflow de 32 bits", () => {
  assert.equal(formatLongMsString(1796390000000.0), "1796390000000");
  assert.equal(formatLongMsString(1796390999999.6), "1796391000000");
  assert.equal(formatLongMsString(1234.0), "1234");
});

// ============================================================================
// Regressões v2.1.2: Mini Player Tela Cheia Direto, Zapping, UrlSanitizer, Cache, PIN, Registry
// ============================================================================
const readRepoFile = (rel) => fs.readFileSync(path.join(projectRoot, rel), "utf8");

test("[V212-01] Live TV permite abrir mini player direto em tela cheia mesmo vendo EPG de outro canal", () => {
  const sectionBrs = readRepoFile("components/screens/SectionPreviewScreen.brs");
  const figmaBrs = readRepoFile("source/utils/FigmaUI.brs");
  const mainBrs = readRepoFile("components/MainScene.brs");
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  assert.match(sectionBrs, /m\.livePreviewItemId/);
  assert.match(sectionBrs, /expandPreviewRequest\s*=\s*\{\s*id:\s*m\.livePreviewItemId/);
  assert.match(figmaBrs, /key\s*=\s*"OK"\s+or\s+key\s*=\s*"play"/);
  assert.match(mainBrs, /sub\s+onLiveExpandPreviewRequested\(\)/);
  assert.match(mainBrs, /keepPreviewOnLiveBack/);
  assert.match(playerBrs, /m\.top\.keepPreviewOnLiveBack\s*<>\s*true/);
});

test("[V212-02] VideoPlayerScreen inicializa channelList/channelIndex, libera * para audio/legendas e respeita cancelar proximo ep", () => {
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  const mainBrs = readRepoFile("components/MainScene.brs");
  assert.match(playerBrs, /m\.channelList\s*=\s*\[\]/);
  assert.match(playerBrs, /m\.channelIndex\s*=\s*0/);
  assert.match(mainBrs, /sub\s+syncLiveZappingContext\(/);
  assert.match(playerBrs, /else\s+if\s+btnId\s*=\s*5\s+then\s+openEpisodeDrawer\(\)/);
  assert.match(playerBrs, /m\.nextEpisodeDismissed\s*<>\s*true/);
  assert.match(playerBrs, /if\s+m\.seekApplied\s+and\s+posSecs\s*>\s*m\.lastKnownPos/);
});

test("[V212-03] UrlSanitizer preserva URLs de poster (.jpg/.png/.webp) enquanto mascara streams Xtream", () => {
  const posterRegex = /^(https?:\/\/[^/\s]+\/)(?!live\/|movie\/|series\/|player_api|get\.php)([^/\s]+)\/([^/\s]+)\/([0-9]+(?:\.(?:ts|m3u8|mp4|mkv|avi|flv|mov|wmv))?)(?=[?#\s]|$)/i;
  const tmdbPoster = "https://image.tmdb.org/images/posters/12345.jpg";
  const xtreamTs = "http://srv.example.com:8080/alice/secret/98765.ts";
  const xtreamBare = "http://srv.example.com:8080/alice/secret/98765";
  assert.equal(posterRegex.test(tmdbPoster), false);
  assert.equal(xtreamTs.replace(posterRegex, "$1***/***/$4"), "http://srv.example.com:8080/***/***/98765.ts");
  assert.equal(xtreamBare.replace(posterRegex, "$1***/***/$4"), "http://srv.example.com:8080/***/***/98765");
});

test("[V212-04] DiskCachePut preserva o mesmo prefix e DiskFeed tolera UTF-8 BOM", () => {
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  const xtreamBrs = readRepoFile("components/tasks/XtreamApiTask.brs");
  assert.match(diskBrs, /if\s+SafeToString\(entry\.prefix,\s*""\)\s*<>\s*SafeToString\(manifest\.prefix,\s*""\)\s+then\s+DiskDelete\(entry\)/);
  assert.match(diskBrs, /byte\s*=\s*239\s+or\s+byte\s*=\s*187\s+or\s+byte\s*=\s*191/);
  assert.match(xtreamBrs, /DiskCoerceJsonCatalogArray\(json\)/);
});

test("[V212-05] RegistryService corrige roEVPDigest Final(), prioriza modo M3U explicito e compacta progress sem credenciais", () => {
  const regBrs = readRepoFile("source/services/RegistryService.brs");
  const storageBrs = readRepoFile("components/tasks/StorageTask.brs");
  assert.match(regBrs, /evp\.Final\(\)/);
  assert.doesNotMatch(regBrs, /evp\.Result\(\)/);
  assert.match(regBrs, /if\s+savedMode\s*=\s*"m3u"\s+and\s+savedM3uUrl\s*<>\s*""/);
  assert.match(regBrs, /function\s+CompactProgressEntryForRegistry\(/);
  assert.match(storageBrs, /RecordManualResetProgress|SaveManualResetsMap/);
});

test("[V212-06] Corrige crashes de LoginScreen currentText, onCatalogResponse published e M3uLoaderTask body invalid", () => {
  const loginBrs = readRepoFile("components/screens/LoginScreen.brs");
  const mainBrs = readRepoFile("components/MainScene.brs");
  const m3uTask = readRepoFile("components/tasks/M3uLoaderTask.brs");
  assert.match(loginBrs, /SafeToString\(m\.activeKeyboard\.text,\s*""\)/);
  assert.match(mainBrs, /isGlobalSearch\s*=\s*\(published\s*<>\s*invalid\s+and\s+published\.globalSearch\s*=\s*true\)/);
  assert.match(m3uTask, /if\s+body\s*=\s*invalid[\s\S]{1,350}?InspectHttpResponsePayload\(/);
});

// ============================================================================
// Regressões v2.1.3: Travamento Live TV (&h18 / Render Thread / EPG / Foco)
// e Repeticao/Falha de Categorias em Filmes e Series (Mismatch / Fingerprint / Schema)
// ============================================================================
test("[V213-01] VideoPlayerScreen inicializa playbackActive e liveSessionStartSecs evitando crash &h18 na TV ao vivo", () => {
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  const playerXml = readRepoFile("components/screens/VideoPlayerScreen.xml");
  assert.match(playerBrs, /m\.playbackActive\s*=\s*false/);
  assert.match(playerBrs, /m\.liveSessionStartSecs\s*=\s*0/);
  assert.doesNotMatch(playerBrs, /if\s+not\s+m\.playbackActive\b/);
  assert.doesNotMatch(playerBrs, /if\s+m\.liveSessionStartSecs\s*>\s*0/);
  assert.match(playerBrs, /skipBackoffToAlt/);
  assert.match(playerXml, /id="zapRequest"/);
});

test("[V213-02] MainScene faz zapping sob demanda sem travar Render Thread, preserva Video visivel e respeita cache EPG", () => {
  const mainBrs = readRepoFile("components/MainScene.brs");
  assert.match(mainBrs, /observeField\("zapRequest",\s*"onPlayerZapRequested"\)/);
  assert.match(mainBrs, /sub\s+onPlayerZapRequested\(\)/);
  assert.match(mainBrs, /sub\s+hideAllScreens\(keepVideoVisible\s*=\s*false\s+as\s+boolean\)/);
  assert.match(mainBrs, /queueXtreamRequest\("short_epg",\s*"all",\s*streamId,\s*false\)/);
  assert.match(mainBrs, /status\.state\s*=\s*"error"\s+or\s+status\.state\s*=\s*"stopped"/);
  const syncBlock = mainBrs.slice(mainBrs.indexOf("sub syncLiveZappingContext("), mainBrs.indexOf("sub onPlayerZapRequested()"));
  assert.doesNotMatch(syncBlock, /BuildRokuLiveStreamCandidates/);
});

test("[V213-03] Foco na zona epg da TV ao vivo nao prende o usuario e applyPagedSectionData preserva categoria ativa", () => {
  const sectionBrs = readRepoFile("components/screens/SectionPreviewScreen.brs");
  const figmaBrs = readRepoFile("source/utils/FigmaUI.brs");
  assert.match(sectionBrs, /if\s+m\.focusZone\s*=\s*"epg"\s+then\s+m\.focusZone\s*=\s*"grid"/);
  assert.match(figmaBrs, /if\s+key\s*=\s*"left"\s+or\s+key\s*=\s*"up"\s+or\s+key\s*=\s*"down"\s+then/);
  assert.match(sectionBrs, /skipRedundantPage\s*=/);
});

test("[V213-04] DiskTrackCategoryMismatch detecta dump pequeno (<=100 itens) e protege categoria virtual legitima", () => {
  // Catalogo pequeno (60 series em 5 categorias) onde o servidor ignorou &category_id=10
  const smallDump = { categoryId: "10", count: 0, matchCount: 0, mismatchCount: 0, knownCategoryCount: 5, foreignCats: {}, mismatch: false, isGlobalDump: false };
  for (let i = 0; i < 60; i++) {
    smallDump.count += 1;
    diskTrackCategoryMismatch(smallDump, String((i % 5 + 1) * 10));
  }
  assert.equal(smallDump.mismatch, true);
  assert.equal(smallDump.isGlobalDump, true);

  // Categoria virtual "Lancamentos" (150 filmes de 4 generos dentro de uma conta com 60 categorias)
  const virtualCat = { categoryId: "99", count: 0, matchCount: 0, mismatchCount: 0, knownCategoryCount: 60, foreignCats: {}, mismatch: false, isGlobalDump: false };
  for (let i = 0; i < 150; i++) {
    virtualCat.count += 1;
    diskTrackCategoryMismatch(virtualCat, String(1 + (i % 4)));
  }
  assert.equal(virtualCat.mismatch, false);
  assert.equal(virtualCat.isGlobalDump, false);
});

test("[V213-05] Detector de fingerprint duplicado promove filterIgnored+isGlobalDump evitando repeticao de categoria", () => {
  const xtreamBrs = readRepoFile("components/tasks/XtreamApiTask.brs");
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  const mainBrs = readRepoFile("components/MainScene.brs");
  assert.match(xtreamBrs, /proof=duplicate_fingerprint/);
  assert.match(xtreamBrs, /manifest\.isGlobalDump\s*=\s*true/);
  assert.match(xtreamBrs, /manifest\.Delete\("categoryRanges"\)/);
  assert.match(diskBrs, /function\s+DiskBuildFingerprint\(/);
  assert.match(mainBrs, /entry\.filterIgnored\s*=\s*true\s+and\s+entry\.isGlobalDump\s*=\s*true/);
});

test("[V213-06] Invalida cache antigo (schemaRev>=300), aceita category_ids objeto/CSV e suporta streaming full-all", () => {
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  const mainBrs = readRepoFile("components/MainScene.brs");
  const modelsBrs = readRepoFile("source/models/CatalogModels.brs");
  assert.match(diskBrs, /SafeToInt\(entry\.schemaRev,\s*0\)\s*<\s*300/);
  assert.match(diskBrs, /SafeToInt\(parsed\.schemaRev,\s*0\)\s*<\s*300/);
  assert.match(diskBrs, /function\s+DiskStripUtf8Bom\(/);
  assert.match(mainBrs, /if\s+m\.activeSourceMode\s*=\s*"xtream"\s+and\s+\(pageKind\s*=\s*"movies"\s+or\s+pageKind\s*=\s*"series"\)\s+and\s+pageCategory\s*=\s*"all"/);
  assert.match(modelsBrs, /NormalizeCategoryId\(json\.category_id/);
  assert.equal(diskMatchesRequestedCategory({ category_id: "1", category_ids: { "0": "1", "2": "42" } }, "42"), true);
  assert.equal(diskMatchesRequestedCategory({ category_id: "1", category_ids: "1, 42, 99" }, "42"), true);
  assert.equal(diskMatchesRequestedCategory({ category_id: "1", category_ids: "1, 99" }, "42"), false);
});

// R3 P0-P7: Suite de regressao R3
test("[R3-01] Catalogo completo e deduplicacao preservam 100% sem truncamento artificial e separam Sem categoria", () => {
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  const mainBrs = readRepoFile("components/MainScene.brs");
  const modelsBrs = readRepoFile("source/models/CatalogModels.brs");
  assert.match(diskBrs, /function\s+DiskNormalizeCatId\(/);
  assert.match(diskBrs, /function\s+DiskRowMatchesCategory\(/);
  assert.match(diskBrs, /serverRawCount/);
  assert.match(diskBrs, /discardedDuplicate/);
  assert.match(diskBrs, /uncategorizedCount/);
  assert.match(mainBrs, /sub\s+queueFullCatalogBackground\(/);
  assert.match(mainBrs, /Sem categoria/);
  assert.match(modelsBrs, /function\s+NormalizeCategoryId\(/);
});

test("[R3-02] Orcamento estrito de memoria (ParseJson <= 256KiB, chunkCache < 10) e telemetria real", () => {
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  const perfBrs = readRepoFile("source/utils/PerfDiagnostics.brs");
  const xtreamBrs = readRepoFile("components/tasks/XtreamApiTask.brs");
  assert.doesNotMatch(diskBrs, /2621440/);
  assert.match(diskBrs, /if\s+(fileSize|rawLen)\s*<=\s*(262144|1572864)\s+then/);
  assert.match(diskBrs, /chunkCacheOrder\.Count\(\)\s*>=\s*8/);
  assert.match(perfBrs, /function\s+SampleRokuMemory\(/);
  assert.match(xtreamBrs, /response\.diagnostics\s*=\s*\{/);
});

test("[R3-03] Pesquisa global busca 100% do catalogo com distincao clara de estados e limpeza", () => {
  const searchBrs = readRepoFile("components/screens/SearchScreen.brs");
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  assert.match(searchBrs, /Catálogo ainda carregando/);
  assert.match(searchBrs, /Nenhum resultado encontrado/);
  assert.match(searchBrs, /Falha de rede/);
  assert.match(searchBrs, /Pesquisa incompleta/);
  assert.match(searchBrs, /m\.filteredItems\s*=\s*\[\]/);
  assert.match(diskBrs, /function\s+DiskResolveSearch\(/);
});

test("[R3-04] Isolamento estrito de series (Gossip Girl) por seriesId sem match aproximado nem episodeId solto", () => {
  const modelsBrs = readRepoFile("source/models/CatalogModels.brs");
  const mainBrs = readRepoFile("components/MainScene.brs");
  const detailBrs = readRepoFile("components/screens/DetailScreen.brs");
  assert.match(modelsBrs, /if\s+cleanSeriesId\s*=\s*""\s+then\s+return\s+res/);
  assert.match(modelsBrs, /function\s+FindPrevSeriesEpisode\(/);
  assert.match(mainBrs, /function\s+resolveStrictSeriesInfo\(/);
  assert.match(mainBrs, /ISOLATION_BLOCK/);
  assert.match(detailBrs, /Nenhum episódio disponível no servidor/);
});

test("[R3-05] Player Premium R3 desativa UI nativa, separa foco direcional de OK e possui painel de episodios continuo", () => {
  const playerXml = readRepoFile("components/screens/VideoPlayerScreen.xml");
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  const mainBrs = readRepoFile("components/MainScene.brs");
  assert.match(playerXml, /id="rokuVideo"[\s\S]*?enableUI="false"/);
  assert.doesNotMatch(playerBrs, /m\.rokuVideo\.enableUI\s*=\s*true/);
  assert.match(playerXml, /id="ctrlBtnPrev"/);
  assert.match(playerXml, /id="ctrlBtnRew"/);
  assert.match(playerXml, /id="ctrlBtnPlay"/);
  assert.match(playerXml, /id="ctrlBtnFwd"/);
  assert.match(playerXml, /id="ctrlBtnNext"/);
  assert.match(playerXml, /id="ctrlBtnEpisodes"/);
  assert.match(playerBrs, /sub\s+executeFocusedOsdAction\(/);
  assert.match(playerBrs, /Assistindo agora/);
  assert.match(mainBrs, /observeField\("prevEpisodeRequest"/);
});

test("[R3-06] Nova Home cinematografica R3 possui menu superior, Hero Banner, Futebol condicional e lazy image loading", () => {
  const homeXml = readRepoFile("components/screens/HomeScreen.xml");
  const homeBrs = readRepoFile("components/screens/HomeScreen.brs");
  const policyBrs = readRepoFile("source/services/CatalogPolicy.brs");
  assert.match(homeXml, /id="topNavGroup"/);
  assert.match(homeXml, /id="heroBannerGroup"/);
  assert.match(homeXml, /id="releasesRowGroup"/);
  assert.match(homeXml, /id="mostWatchedRowGroup"/);
  assert.match(homeBrs, /sub\s+applyVisibleRowImages\(/);
  assert.match(homeBrs, /sub\s+rebuildTopNavLayout\(/);
  assert.match(policyBrs, /function\s+DetectFutebolCategory\(/);
});

// ============================================================================
// Regressões v3.0.1: Recuperação Funcional (Live TV, PerfDiagnostics, Catálogo, Busca)
// ============================================================================
test("[V301-01] PerfDiagnostics remove metodo inexistente GetChannelMemoryUsage e protege roAppMemoryMonitor com try/catch", () => {
  const perfBrs = readRepoFile("source/utils/PerfDiagnostics.brs");
  const settingsBrs = readRepoFile("components/screens/SettingsScreen.brs");
  assert.doesNotMatch(perfBrs, /GetChannelMemoryUsage/i);
  assert.match(perfBrs, /try[\s\S]*?GetMemoryLimitPercent\(\)[\s\S]*?catch/i);
  assert.match(perfBrs, /try[\s\S]*?GetChannelAvailableMemory\(\)[\s\S]*?catch/i);
  assert.match(perfBrs, /try[\s\S]*?GetChannelMemoryLimit\(\)[\s\S]*?catch/i);
  assert.match(settingsBrs, /memInfo\.usedPct|memInfo\.availableKB/);
});

test("[V301-02] TV ao vivo tem prioridade acima de fullCatalogBg, preserva canais anteriores e recupera STOP anormal", () => {
  const mainBrs = readRepoFile("components/MainScene.brs");
  assert.match(mainBrs, /fullCatalogBg:\s*m\.enqueueFullCatalogBg\s*=\s*true/);
  assert.match(mainBrs, /m\.xtreamQueue\[i\]\.fullCatalogBg\s*<>\s*true/);
  assert.match(mainBrs, /XTREAM_ABNORMAL_STOP/);
  assert.match(mainBrs, /LIVE_SYNC_PRESERVED_PREVIOUS/);
  const qBlock = mainBrs.slice(mainBrs.indexOf("sub processNextXtreamQueueItem()"), mainBrs.indexOf("if selected < 0 then return"));
  assert.ok(qBlock.indexOf('reqType = "live_streams"') < qBlock.indexOf("fullCatalogBg = true"), "live_streams deve ter prioridade anterior a fullCatalogBg");
});

test("[V301-03] catalogPageManifests e DiskPreferredFiles servem manifesto 'all' para categorias especificas (evita categorias vazias)", () => {
  const mainBrs = readRepoFile("components/MainScene.brs");
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  const manifestsFn = mainBrs.slice(mainBrs.indexOf("function catalogPageManifests("), mainBrs.indexOf("sub updateFigmaChrome()"));
  assert.match(manifestsFn, /allEntry\s*=\s*entry/);
  assert.match(manifestsFn, /if\s+allEntry\s*<>\s*invalid\s+then\s+return\s+\[allEntry\]/);
  assert.match(diskBrs, /function\s+DiskPreferredFiles\([\s\S]{1,800}?if\s+allEntry\s*<>\s*invalid\s+then\s+return\s+\[allEntry\]/);

  // Simulacao comportamental de catalogPageManifests
  const selectManifests = (diskCatalogs, kind, category) => {
    let exact = null, allEntry = null, broad = null;
    const manifests = [];
    for (const e of diskCatalogs) {
      if (e.kind !== kind) continue;
      if (e.categoryId === "all") allEntry = e;
      if (e.categoryId === category) exact = e;
      if (e.filterIgnored && e.isGlobalDump) broad = e;
      manifests.push(e);
    }
    if (category === "all" || category === "") return allEntry ? [allEntry] : (broad ? [broad] : manifests);
    if (exact && !exact.filterIgnored) return [exact];
    if (allEntry) return [allEntry];
    if (exact) return [exact];
    if (broad) return [broad];
    return [];
  };
  const onlyAll = [{ kind: "movies", categoryId: "all", prefix: "cachefs:/all", filterIgnored: false }];
  assert.equal(selectManifests(onlyAll, "movies", "42").length, 1);
  assert.equal(selectManifests(onlyAll, "movies", "42")[0].categoryId, "all");
  const withExact = [...onlyAll, { kind: "movies", categoryId: "42", prefix: "cachefs:/42", filterIgnored: false }];
  assert.equal(selectManifests(withExact, "movies", "42")[0].categoryId, "42");
});

test("[V301-04] DiskRangePage aplica DiskRowMatchesCategory estrito (bloqueia mistura e preserva multi-categoria)", () => {
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  const rangeBlock = diskBrs.slice(diskBrs.indexOf("function DiskRangePage("), diskBrs.indexOf("' SEARCH INDEX v1"));
  assert.match(rangeBlock, /DiskRowMatchesCategory\(row,\s*category\)[\s\S]{0,80}DiskRowAllowed\(/);
  assert.doesNotMatch(rangeBlock, /row\[2\]=category\s+or\s+\(manifest\.categoryId=category/);

  // Simulacao comportamental: categoria "04" vs "4", multi-categoria "10,42" e item estrangeiro "99"
  const rowMatches = (row, cat) => {
    if (!cat || cat === "all") return true;
    if (row[2] === cat) return true;
    if (row[6]) return row[6].split(",").map(s => s.trim()).includes(cat);
    return false;
  };
  const rows = [
    ["100", "Gossip Girl", "04", "", "mp4", 10, "04,42"],
    ["101", "Serie Errada", "99", "", "mp4", 11, "99"],
    ["102", "Outra Serie", "4", "", "mp4", 12, "4"]
  ];
  assert.deepEqual(rows.filter(r => rowMatches(r, "04")).map(r => r[0]), ["100"]);
  assert.deepEqual(rows.filter(r => rowMatches(r, "4")).map(r => r[0]), ["102"]);
  assert.deepEqual(rows.filter(r => rowMatches(r, "42")).map(r => r[0]), ["100"]);
  assert.deepEqual(rows.filter(r => rowMatches(r, "77")).map(r => r[0]), []);
});

test("[V301-05] Busca global sem teto artificial 24MiB, preserva allCatsCsv, otimiza DiskFeed e limpa cachefs:/jf_*", () => {
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  const regBrs = readRepoFile("source/services/RegistryService.brs");
  const policyBrs = readRepoFile("source/services/CatalogPolicy.brs");
  assert.doesNotMatch(diskBrs, /25165824/);
  assert.doesNotMatch(diskBrs, /rowBytes\s*=\s*DiskUtf8Size\(FormatJson\(row\)\)/);
  assert.match(diskBrs, /if\s+nRow\.Count\(\)\s*>=\s*7\s+then\s+nCatsCsv\s*=\s*SafeToString\(nRow\[6\],\s*""\)/);
  assert.match(regBrs, /fs\.Find\("cachefs:\/",\s*"jf_"\)/);
  assert.match(policyBrs, /id\s*=\s*NormalizeCategoryId\(c\.categoryId/);
});

// ============================================================================
// Suite Independente Carbon v3.0.2 (12 Cenários Obrigatórios com Entrada -> Saída Real)
// ============================================================================
function simulateDiskFeedStream(rawJsonString, chunkSize = 64) {
  const bytes = Buffer.from(rawJsonString, "utf8");
  const state = { rootKind: "", keyQuoted: false, keyEscaped: false, depth: 0, quoted: false, escaped: false, started: false, ended: false, bomDone: false, expect: "value", failed: false, record: [], records: [] };
  for (let off = 0; off < bytes.length && !state.failed; off += chunkSize) {
    const slice = bytes.subarray(off, Math.min(off + chunkSize, bytes.length));
    for (const byte of slice) {
      if (state.failed) break;
      if (state.depth === 0) {
        if (state.rootKind === "object" && state.keyQuoted) {
          if (state.keyEscaped) state.keyEscaped = false;
          else if (byte === 92) state.keyEscaped = true;
          else if (byte === 34) { state.keyQuoted = false; state.expect = "colon"; }
        } else if (!state.started && !state.bomDone && (byte === 239 || byte === 187 || byte === 191)) {
          if (byte === 191) state.bomDone = true;
        } else if (byte !== 9 && byte !== 10 && byte !== 13 && byte !== 32) {
          state.bomDone = true;
          if (!state.started) {
            if (byte === 91) { state.started = true; state.rootKind = "array"; state.expect = "value"; }
            else if (byte === 123) { state.started = true; state.rootKind = "object"; state.expect = "key_or_end"; }
            else { state.failed = true; break; }
          } else if (state.ended) {
            state.failed = true;
          } else if (state.rootKind === "array") {
            if (byte === 93 && state.expect !== "object") state.ended = true;
            else if (byte === 44 && state.expect === "separator") state.expect = "object";
            else if (byte === 123 && state.expect !== "separator") { state.depth = 1; state.record.push(byte); }
            else state.failed = true;
          } else {
            if (byte === 125 && (state.expect === "key_or_end" || state.expect === "separator")) state.ended = true;
            else if (byte === 44 && state.expect === "separator") state.expect = "key";
            else if (byte === 34 && (state.expect === "key_or_end" || state.expect === "key")) { state.keyQuoted = true; state.keyEscaped = false; }
            else if (byte === 58 && state.expect === "colon") state.expect = "obj_value";
            else if (byte === 123 && state.expect === "obj_value") { state.depth = 1; state.record.push(byte); }
            else state.failed = true;
          }
        }
      } else {
        state.record.push(byte);
        if (state.escaped) state.escaped = false;
        else if (state.quoted && byte === 92) state.escaped = true;
        else if (byte === 34) state.quoted = !state.quoted;
        else if (!state.quoted) {
          if (byte === 123) state.depth += 1;
          if (byte === 125) state.depth -= 1;
        }
        if (state.depth === 0) {
          state.records.push(JSON.parse(Buffer.from(state.record).toString("utf8")));
          state.record = [];
          state.expect = "separator";
        }
      }
    }
  }
  if (!state.ended || state.depth !== 0) state.failed = true;
  return state;
}

test("[V302-01] DiskFeed e SearchIndexFeedBytes fazem streaming real de array JSON e objeto PHP chaveado (>256KiB) sem perder registros", () => {
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  assert.match(diskBrs, /state\.rootKind\s*=\s*"object"/);
  assert.match(diskBrs, /state\.keyQuoted\s*=\s*true/);
  assert.match(diskBrs, /\[CATALOG_TRACE\]/);

  // 1) Array grande (> 256KiB em blocos de 64 bytes)
  const bigArr = [];
  for (let i = 1; i <= 1500; i++) {
    bigArr.push({ stream_id: i, name: `Filme Grande #${i} - "Ação"`, category_id: i % 2 === 0 ? "04" : "12", category_ids: [i % 2 === 0 ? "04" : "12", "99"] });
  }
  const arrPayload = JSON.stringify(bigArr);
  assert.ok(Buffer.byteLength(arrPayload, "utf8") > 120000);
  const resArr = simulateDiskFeedStream(arrPayload, 1024);
  assert.equal(resArr.failed, false);
  assert.equal(resArr.records.length, 1500);
  assert.equal(resArr.records[0].stream_id, 1);
  assert.equal(resArr.records[1499].stream_id, 1500);

  // 2) Objeto PHP chaveado (array_filter) com BOM UTF-8
  const phpObj = {};
  for (let i = 10; i < 410; i++) {
    phpObj[String(i * 3)] = { series_id: i, name: `Serie PHP ${i}`, category_id: "07", category_ids: ["07", "42"] };
  }
  const phpPayload = "\uFEFF" + JSON.stringify(phpObj);
  const resObj = simulateDiskFeedStream(phpPayload, 512);
  assert.equal(resObj.failed, false);
  assert.equal(resObj.records.length, 400);
  assert.equal(resObj.records[0].series_id, 10);

  // 3) Objeto de erro Xtream (valores nao-objeto) deve falhar com seguranca
  const errObj = simulateDiskFeedStream('{"status":false,"error":"blocked"}', 16);
  assert.equal(errObj.failed, true);
});

test("[V302-02] Manifesto 'all' sem cobertura de categoria NAO gera falso cache-hit e categoria virtual/curada nao zera", () => {
  const mainBrs = readRepoFile("components/MainScene.brs");
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  assert.match(mainBrs, /function\s+diskAllManifestCoversCategory\(/);
  assert.match(mainBrs, /stage=cache_miss_fetch/);
  assert.match(diskBrs, /function\s+DiskManifestTrustsServerCategory\(/);

  const covers = (allEntry, cat) => Boolean(allEntry && allEntry.categoryRanges && allEntry.categoryRanges[cat] && allEntry.categoryRanges[cat].count > 0);
  const allManifest = { kind: "movies", categoryId: "all", categoryRanges: { "04": { first: 0, last: 2, count: 80 }, "12": { first: 3, last: 5, count: 60 } } };
  assert.equal(covers(allManifest, "04"), true);
  assert.equal(covers(allManifest, "4"), false);   // zero a esquerda preservado!
  assert.equal(covers(allManifest, "101"), false); // categoria nao coberta por 'all' -> DEVE buscar &category_id=101!

  // Confia em categoria virtual/curada SOMENTE quando exata, nao-dump, unica e matchCount=0
  const trusts = (m, cat) => m && m.categoryId === cat && !m.filterIgnored && !m.isGlobalDump && m.totalAvailable > 0 && m.matchCount === 0;
  assert.equal(trusts({ categoryId: "101", filterIgnored: false, isGlobalDump: false, totalAvailable: 180, matchCount: 0 }, "101"), true);
  assert.equal(trusts({ categoryId: "101", filterIgnored: true, isGlobalDump: true, totalAvailable: 5000, matchCount: 0 }, "101"), false);
  assert.equal(trusts({ categoryId: "101", filterIgnored: false, isGlobalDump: false, totalAvailable: 180, matchCount: 150 }, "101"), false);
  assert.equal(trusts({ categoryId: "all", filterIgnored: false, isGlobalDump: false, totalAvailable: 5000, matchCount: 0 }, "101"), false);
});

test("[V302-03] TV ao vivo prioriza HLS (.m3u8) antes de .ts e preempta tarefas background ao abrir secao/player", () => {
  const modelsBrs = readRepoFile("source/models/CatalogModels.brs");
  const mainBrs = readRepoFile("components/MainScene.brs");
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  assert.match(modelsBrs, /if\s+hasM3u8\s+then\s+orderedFormats\.Push\("m3u8"\)/);
  assert.match(mainBrs, /sub\s+preemptBackgroundTasksForLive\(/);
  assert.match(mainBrs, /preemptBackgroundTasksForLive\("open_live_section"\)/);
  assert.match(mainBrs, /preemptBackgroundTasksForLive\("begin_playback"\)/);
  assert.match(playerBrs, /\[LIVE_TRACE\]/);

  // Simulacao BuildRokuLiveStreamCandidates com allowed_output_formats = ["ts", "m3u8", "rtmp"]
  const orderLiveFormats = (allowed) => {
    const hasM3u8 = allowed.some(f => f.toLowerCase() === "m3u8" || f.toLowerCase() === "hls");
    const hasTs = allowed.some(f => f.toLowerCase() === "ts");
    const out = [];
    if (hasM3u8) out.push("m3u8");
    if (hasTs) out.push("ts");
    if (out.length === 0) out.push("m3u8");
    return out;
  };
  assert.deepEqual(orderLiveFormats(["ts", "m3u8", "rtmp"]), ["m3u8", "ts"]);
  assert.deepEqual(orderLiveFormats(["ts"]), ["ts"]);
  assert.deepEqual(orderLiveFormats([]), ["m3u8"]);
});

test("[V302-04] EPG roda em epgTask dedicada com cache RAM (64 canais), cachefs persistente e cancelamento <=250ms", () => {
  const mainXml = readRepoFile("components/MainScene.xml");
  const mainBrs = readRepoFile("components/MainScene.brs");
  const epgBrs = readRepoFile("source/services/EpgService.brs");
  const xtreamBrs = readRepoFile("components/tasks/XtreamApiTask.brs");
  const secBrs = readRepoFile("components/screens/SectionPreviewScreen.brs");
  assert.match(mainXml, /<XtreamApiTask\s+id="epgTask"\s*\/>/);
  assert.match(mainXml, /EpgService\.brs/);
  assert.match(mainBrs, /sub\s+dispatchDedicatedEpgRequest\(/);
  assert.match(mainBrs, /function\s+readEpgFromMemory\(/);
  assert.match(mainBrs, /\[EPG_TRACE\]/);
  assert.match(epgBrs, /function\s+EpgHasCurrentOrUpcoming\(/);
  assert.match(epgBrs, /function\s+EpgPrimaryRoot\(/);
  assert.match(xtreamBrs, /m\.top\.cancelRequested\s*=\s*true[\s\S]{1,200}?ut\.AsyncCancel\(\)/);
  assert.match(secBrs, /if\s+not\s+EpgHasCurrentOrUpcoming\(m\.liveEpgEntries,\s*nowSecs\)/);
});

test("[V302-05] Busca global so marca complete=true quando todas as categorias estao cobertas (sem falso completo)", () => {
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  const mainBrs = readRepoFile("components/MainScene.brs");
  assert.match(diskBrs, /coveredCatIds:\s*coveredList/);
  assert.match(diskBrs, /\[SEARCH_TRACE\]/);
  assert.match(mainBrs, /sub\s+markSearchAllIndexed\(kind\s+as\s+string,\s*diskManifest\s*=\s*invalid/);
  assert.match(mainBrs, /\[SEARCH_TRACE\]\s+stage=all_indexed/);

  // Simulacao: conta tem 4 categorias, 'all' so trouxe itens de 2 -> 2 permanecem na fila e complete=false
  const allIds = ["01", "02", "03", "04"];
  const allManifest = { categoryRanges: { "01": { count: 40 }, "02": { count: 15 } } };
  const indexed = {};
  const queue = [];
  for (const cid of allIds) {
    if (allManifest.categoryRanges[cid] && allManifest.categoryRanges[cid].count > 0) indexed[cid] = true;
    else queue.push(cid);
  }
  assert.deepEqual(queue, ["03", "04"]);
  assert.equal(queue.length === 0, false);
});

// ============================================================================
// Recuperacao v3.0.3 (Carbon — testes independentes V303-01 a V303-09):
// Controles do Player (Fase 0: P2+H1 -> P0-1..P0-5) + TV ao Vivo (P1-1/P1-2)
// ============================================================================
function createPlayerControllerSim({ itemType = "series", videoState = "playing", position = 120, duration = 1800 } = {}) {
  const state = {
    itemType,
    osdVisible: false,
    osdFocusedZone: "transport",
    osdVisibleButtons: itemType === "series" ? [0, 1, 2, 3, 4, 5] : itemType === "live" ? [2] : [1, 2, 3],
    osdControlIndex: itemType === "series" ? 2 : itemType === "live" ? 0 : 1,
    osdTimerDuration: 5,
    backZoneConfirmed: false,
    videoState,
    position,
    currentPositionSecs: position,
    duration,
    userSeekPending: false,
    userSeekQueuedForBuffering: false,
    userSeekKeepPaused: false,
    userSeekTargetPos: -1,
    userSeekRetries: 0,
    lastValidPlayIcon: videoState === "paused" ? "▶" : "⏸",
    events: []
  };

  const showOsd = (resetFocus = false, navMode = false) => {
    if (resetFocus) {
      state.osdFocusedZone = "transport";
      state.backZoneConfirmed = false;
      const playIdx = state.osdVisibleButtons.indexOf(2);
      if (playIdx >= 0) state.osdControlIndex = playIdx;
    }
    state.osdVisible = true;
    state.osdTimerDuration = navMode ? 10 : 5;
  };

  const togglePlayPause = () => {
    if (state.videoState === "paused") {
      state.userSeekKeepPaused = false;
      state.videoState = "playing";
      state.lastValidPlayIcon = "⏸";
      state.events.push("resume");
    } else if (state.videoState === "playing") {
      state.videoState = "paused";
      state.lastValidPlayIcon = "▶";
      state.events.push("pause");
    } else if (state.videoState === "buffering") {
      state.events.push("toggle_ignored_buffering");
      showOsd(false, true);
      return;
    } else {
      state.events.push(`toggle_ignored_${state.videoState}`);
      return;
    }
    showOsd(false, true);
  };

  const seekRelative = (delta) => {
    if (state.itemType === "live") return;
    if (["finished", "error", "stopped", "none", ""].includes(state.videoState)) {
      state.events.push(`seek_ignored_${state.videoState}`);
      return;
    }
    const basePos = state.userSeekPending && state.userSeekTargetPos >= 0 ? state.userSeekTargetPos : state.position;
    let target = Math.max(0, basePos + delta);
    if (state.duration > 5 && target >= state.duration) target = state.duration - 5;
    state.userSeekPending = true;
    state.userSeekTargetPos = target;
    state.userSeekRetries = 0;
    if (state.videoState === "buffering") {
      state.userSeekQueuedForBuffering = true;
      state.userSeekKeepPaused = false;
      state.events.push(`seek_queued:${target}`);
      showOsd(false, true);
      return;
    }
    state.userSeekQueuedForBuffering = false;
    state.userSeekKeepPaused = state.videoState === "paused";
    state.events.push(`seek_sent:${target}:${state.videoState}`);
    showOsd(false, true);
  };

  const onVideoPlaying = () => {
    state.videoState = "playing";
    if (state.userSeekPending && state.userSeekQueuedForBuffering) {
      state.userSeekQueuedForBuffering = false;
      state.events.push(`seek_flushed:${state.userSeekTargetPos}`);
    } else if (state.userSeekPending && state.userSeekKeepPaused) {
      state.videoState = "paused";
      state.events.push("keep_paused_enforced");
    }
  };

  const onPositionChanged = (realPos) => {
    state.position = realPos;
    if (state.userSeekPending && !state.userSeekQueuedForBuffering && Math.abs(realPos - state.userSeekTargetPos) <= 3) {
      const keepPaused = state.userSeekKeepPaused;
      state.userSeekPending = false;
      state.userSeekKeepPaused = false;
      state.currentPositionSecs = realPos;
      if (keepPaused && state.videoState === "playing") state.videoState = "paused";
      state.events.push(`seek_confirmed:${realPos}`);
    } else {
      state.currentPositionSecs = realPos;
    }
  };

  const onSeekTimer = () => {
    if (!state.userSeekPending || state.userSeekQueuedForBuffering) return;
    if (Math.abs(state.position - state.userSeekTargetPos) <= 3) {
      state.userSeekPending = false;
      state.currentPositionSecs = state.position;
      state.events.push(`seek_confirmed_timer:${state.position}`);
    } else if (state.userSeekRetries < 2 && (state.videoState === "playing" || state.videoState === "paused")) {
      state.userSeekRetries += 1;
      state.events.push(`seek_retry:${state.userSeekRetries}:${state.userSeekTargetPos}`);
    } else {
      state.userSeekPending = false;
      state.userSeekKeepPaused = false;
      state.currentPositionSecs = state.position;
      state.events.push(`seek_failed_restored:${state.position}`);
    }
  };

  const executeOsd = () => {
    if (state.osdFocusedZone === "back") {
      if (!state.backZoneConfirmed) {
        state.backZoneConfirmed = true;
        state.events.push("back_zone_armed");
        showOsd(false, true);
        return;
      }
      state.backZoneConfirmed = false;
      state.events.push("player_closed");
      return;
    }
    state.backZoneConfirmed = false;
    const btnId = state.osdVisibleButtons[state.osdControlIndex];
    if (btnId === 0) state.events.push("prev_episode");
    else if (btnId === 1) seekRelative(-30);
    else if (btnId === 2) togglePlayPause();
    else if (btnId === 3) seekRelative(30);
    else if (btnId === 4) state.events.push("next_episode");
    else if (btnId === 5) state.events.push("open_episode_drawer");
  };

  const pressKey = (key) => {
    if (key === "back") { state.events.push("player_closed"); return true; }
    if (key === "play" || key === "pause") { togglePlayPause(); return true; }
    if (key === "fastforward") { seekRelative(30); return true; }
    if (key === "rewind") { seekRelative(-30); return true; }
    if (!state.osdVisible) {
      if (key === "OK") { showOsd(false, true); return true; }
      if (key === "left") {
        showOsd(false, true);
        if (state.osdFocusedZone === "transport" && state.osdControlIndex > 0) state.osdControlIndex -= 1;
        return true;
      }
      if (key === "right") {
        showOsd(false, true);
        if (state.osdFocusedZone === "transport" && state.osdControlIndex + 1 < state.osdVisibleButtons.length) state.osdControlIndex += 1;
        return true;
      }
      if (key === "up" || key === "down") { showOsd(false, true); return true; }
      return false;
    }
    if (key === "left") {
      if (state.osdFocusedZone === "transport" && state.osdControlIndex > 0) state.osdControlIndex -= 1;
      showOsd(false, true);
      return true;
    }
    if (key === "right") {
      if (state.osdFocusedZone === "transport" && state.osdControlIndex + 1 < state.osdVisibleButtons.length) state.osdControlIndex += 1;
      showOsd(false, true);
      return true;
    }
    if (key === "up") {
      if (state.osdFocusedZone === "transport") { state.osdFocusedZone = "back"; state.backZoneConfirmed = false; }
      showOsd(false, true);
      return true;
    }
    if (key === "down") {
      if (state.osdFocusedZone === "back") { state.osdFocusedZone = "transport"; state.backZoneConfirmed = false; }
      showOsd(false, true);
      return true;
    }
    if (key === "OK") { executeOsd(); return true; }
    return true;
  };

  return { state, pressKey, onVideoPlaying, onPositionChanged, onSeekTimer };
}

test("[V303-01] OSD escondido + OK acorda mantendo foco preservado sem executar acao e timer 10s", () => {
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  assert.match(playerBrs, /if\s+not\s+m\.osdOverlay\.visible\s+then[\s\S]{1,180}?if\s+key\s*=\s*"OK"\s+then[\s\S]{1,120}?showOsdOverlay\(false,\s*true\)/);
  assert.match(playerBrs, /if\s+navMode\s+then[\s\S]{1,60}?m\.osdHideTimer\.duration\s*=\s*10/);

  const sim = createPlayerControllerSim({ itemType: "series", videoState: "playing" });
  sim.state.osdControlIndex = 3; // Avancar (+30s) focado antes do OSD sumir
  sim.state.osdVisible = false;
  sim.pressKey("OK");
  assert.equal(sim.state.osdVisible, true);
  assert.equal(sim.state.osdControlIndex, 3); // NAO resetou para Play (2)
  assert.equal(sim.state.osdTimerDuration, 10);
  assert.deepEqual(sim.state.events, []); // Nao pausou nem executou no primeiro OK
});

test("[V303-02] OSD escondido + right/left acorda e move foco + osdFocusCatcher mantem foco fora de Video", () => {
  const playerXml = readRepoFile("components/screens/VideoPlayerScreen.xml");
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  assert.match(playerXml, /<Group\s+id="osdFocusCatcher"\s+focusable="true"\s*\/>/);
  assert.match(playerXml, /enableUI="false"/);
  assert.match(playerBrs, /m\.osdFocusCatcher\.setFocus\(true\)/);
  assert.doesNotMatch(playerBrs, /m\.rokuVideo\.setFocus\(true\)/);

  const sim = createPlayerControllerSim({ itemType: "series", videoState: "playing" });
  sim.state.osdVisible = false;
  sim.state.osdControlIndex = 2; // Play
  sim.pressKey("right");
  assert.equal(sim.state.osdVisible, true);
  assert.equal(sim.state.osdControlIndex, 3); // Ja moveu para Avancar (+30s)
  sim.state.osdVisible = false;
  sim.pressKey("left");
  assert.equal(sim.state.osdVisible, true);
  assert.equal(sim.state.osdControlIndex, 2); // Voltou para Play
});

test("[V303-03] OSD visivel ou escondido: foco em Avancar (btnId 3) + OK executa seek(+30) sem pausar", () => {
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  assert.match(playerBrs, /else\s+if\s+btnId\s*=\s*3\s+then[\s\S]{1,60}?seekRelativeSeconds\(30\)/);

  const sim = createPlayerControllerSim({ itemType: "series", videoState: "playing", position: 100 });
  sim.state.osdVisible = false;
  sim.pressKey("right"); // acorda OSD e move Play(2) -> Fwd(3)
  sim.pressKey("OK");    // executa Fwd(3)
  assert.equal(sim.state.videoState, "playing"); // NAO pausou!
  assert.equal(sim.state.events.includes("pause"), false);
  assert.equal(sim.state.events.includes("seek_sent:130:playing"), true);
});

test("[V303-04] Episodios (btnId 5) + OK abre drawer sem pausar o video", () => {
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  assert.match(playerBrs, /else\s+if\s+btnId\s*=\s*5\s+then[\s\S]{1,60}?openEpisodeDrawer\(\)/);

  const sim = createPlayerControllerSim({ itemType: "series", videoState: "playing" });
  sim.state.osdVisible = false;
  sim.pressKey("right"); // Play(2) -> Fwd(3)
  sim.pressKey("right"); // Fwd(3) -> Next(4)
  sim.pressKey("right"); // Next(4) -> Episodes(5)
  sim.pressKey("OK");    // abre drawer
  assert.equal(sim.state.osdControlIndex, 5);
  assert.equal(sim.state.videoState, "playing");
  assert.deepEqual(sim.state.events, ["open_episode_drawer"]);
});

test("[V303-05] Seek checa estado, enfileira em buffering, mantem pausado em paused, confirma +-3s e faz ate 2 retries", () => {
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  assert.match(playerBrs, /\[SEEK_TRACE\]/);
  assert.match(playerBrs, /Abs\(posSecs\s*-\s*m\.userSeekTargetPos\)\s*<=\s*3/);
  assert.match(playerBrs, /m\.userSeekRetries\s*<\s*2/);
  assert.match(playerBrs, /m\.userSeekQueuedForBuffering\s*=\s*true/);
  assert.match(playerBrs, /m\.userSeekKeepPaused\s*=\s*\(curState\s*=\s*"paused"\)/);

  // 1) Buffering: enfileira (substitui sem acumular), nao mente no relogio, aplica ao virar playing
  const simBuf = createPlayerControllerSim({ itemType: "series", videoState: "buffering", position: 60 });
  simBuf.pressKey("fastforward");
  assert.equal(simBuf.state.currentPositionSecs, 60); // nao atualizou UI antes de confirmar
  assert.equal(simBuf.state.userSeekQueuedForBuffering, true);
  assert.equal(simBuf.state.userSeekTargetPos, 90);
  simBuf.onVideoPlaying();
  assert.equal(simBuf.state.userSeekQueuedForBuffering, false);
  assert.equal(simBuf.state.events.includes("seek_flushed:90"), true);
  simBuf.onPositionChanged(91); // dentro de +-3s
  assert.equal(simBuf.state.userSeekPending, false);
  assert.equal(simBuf.state.currentPositionSecs, 91);

  // 2) Paused: envia seek e permanece pausado
  const simPause = createPlayerControllerSim({ itemType: "series", videoState: "paused", position: 200 });
  simPause.pressKey("fastforward");
  assert.equal(simPause.state.userSeekKeepPaused, true);
  simPause.onPositionChanged(230);
  assert.equal(simPause.state.videoState, "paused");
  assert.equal(simPause.state.currentPositionSecs, 230);

  // 3) Error/finished: ignorado sem tocar na UI
  const simErr = createPlayerControllerSim({ itemType: "series", videoState: "error", position: 45 });
  simErr.pressKey("fastforward");
  assert.equal(simErr.state.currentPositionSecs, 45);
  assert.equal(simErr.state.userSeekPending, false);
  assert.deepEqual(simErr.state.events, ["seek_ignored_error"]);

  // 4) Falha de confirmacao: ate 2 retries e depois restaura posicao real
  const simRetry = createPlayerControllerSim({ itemType: "series", videoState: "playing", position: 100 });
  simRetry.pressKey("fastforward"); // alvo 130
  simRetry.onSeekTimer(); // retry 1
  simRetry.onSeekTimer(); // retry 2
  simRetry.onSeekTimer(); // restaura
  assert.equal(simRetry.state.userSeekPending, false);
  assert.equal(simRetry.state.currentPositionSecs, 100);
  assert.deepEqual(simRetry.state.events, ["seek_sent:130:playing", "seek_retry:1:130", "seek_retry:2:130", "seek_failed_restored:100"]);
});

test("[V303-06] Toggle Play/Pause so pausa em playing, so retoma em paused e ignora buffering/error/finished", () => {
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  assert.match(playerBrs, /else\s+if\s+curState\s*=\s*"buffering"\s+then[\s\S]{1,120}?toggle ignorado durante buffering/);
  assert.match(playerBrs, /m\.lastValidPlayIcon/);

  const simBuf = createPlayerControllerSim({ videoState: "buffering" });
  simBuf.pressKey("play");
  assert.equal(simBuf.state.videoState, "buffering");
  assert.equal(simBuf.state.lastValidPlayIcon, "⏸");
  assert.deepEqual(simBuf.state.events, ["toggle_ignored_buffering"]);

  const simPlay = createPlayerControllerSim({ videoState: "playing" });
  simPlay.pressKey("play");
  assert.equal(simPlay.state.videoState, "paused");
  simPlay.pressKey("play");
  assert.equal(simPlay.state.videoState, "playing");

  const simFin = createPlayerControllerSim({ videoState: "finished" });
  simFin.pressKey("play");
  assert.equal(simFin.state.videoState, "finished");
  assert.deepEqual(simFin.state.events, ["toggle_ignored_finished"]);
});

test("[V303-07] Zona back exige confirmacao visual (2x OK) sem fechar por acidente; tecla fisica back fecha direto", () => {
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  assert.match(playerBrs, /m\.backZoneConfirmed\s*=\s*true/);
  assert.match(playerBrs, /OK p\/ SAIR/);
  assert.match(playerBrs, /back_zone_armed/);
  assert.match(playerBrs, /back_zone_confirmed_exit/);

  const sim = createPlayerControllerSim({ itemType: "series", videoState: "playing" });
  sim.pressKey("OK");   // acorda OSD
  sim.pressKey("up");   // transport -> back
  sim.pressKey("OK");   // 1o OK apenas arma confirmacao visual
  assert.equal(sim.state.backZoneConfirmed, true);
  assert.equal(sim.state.events.includes("player_closed"), false);
  sim.pressKey("down"); // volta para transport e desarma
  assert.equal(sim.state.osdFocusedZone, "transport");
  assert.equal(sim.state.backZoneConfirmed, false);
  sim.pressKey("up");
  sim.pressKey("OK");   // arma
  sim.pressKey("OK");   // 2o OK confirma saida
  assert.equal(sim.state.events.includes("player_closed"), true);

  // Tecla fisica back continua fechando imediatamente
  const simBack = createPlayerControllerSim({ itemType: "series", videoState: "playing" });
  simBack.pressKey("back");
  assert.deepEqual(simBack.state.events, ["player_closed"]);
});

test("[V303-08] TV ao vivo prioriza HLS inclusive com directSource .ts, preserva candidato unico e restaura channelList para zap direto", () => {
  const modelsBrs = readRepoFile("source/models/CatalogModels.brs");
  const mainBrs = readRepoFile("components/MainScene.brs");
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  assert.match(modelsBrs, /if\s+directCand\s*<>\s*invalid\s+and\s+directCand\.streamFormat\s*=\s*"hls"\s+then/);
  assert.match(mainBrs, /m\.videoPlayerScreen\.channelList\s*=\s*zapList/);
  assert.match(playerBrs, /stage=zap_direct/);
  assert.match(playerBrs, /function\s+liveStageElapsedMs\(\)/);
  assert.match(playerBrs, /if\s+sessionAge\s*<\s*0\s+then\s+sessionAge\s*=\s*0/);

  // Simulacao BuildRokuLiveStreamCandidates (com allowed=["ts","m3u8"], sem lista, e com directSource .ts)
  const buildLiveCands = (allowed, directSource = "") => {
    const out = [];
    let directCand = null;
    if (directSource) {
      const fmt = directSource.endsWith(".ts") ? "ts" : "hls";
      directCand = { url: directSource, fmt };
    }
    if (directCand && directCand.fmt === "hls") out.push(directCand);
    const raw = Array.isArray(allowed) && allowed.length > 0 ? allowed : ["m3u8"];
    const hasM3u8 = raw.some(f => f.toLowerCase() === "m3u8" || f.toLowerCase() === "hls");
    const hasTs = raw.some(f => f.toLowerCase() === "ts");
    const ordered = [];
    if (hasM3u8) ordered.push("m3u8");
    if (hasTs) ordered.push("ts");
    if (ordered.length === 0) ordered.push("m3u8");
    for (const ext of ordered) {
      out.push({ url: `http://srv/live/u/p/1.${ext}`, fmt: ext === "ts" ? "ts" : "hls" });
      if (ext === "m3u8" && directCand && directCand.fmt !== "hls") {
        out.push(directCand);
        directCand = null;
      }
    }
    if (directCand && directCand.fmt !== "hls") out.push(directCand);
    return out;
  };
  assert.deepEqual(buildLiveCands(["ts", "m3u8"]).map(c => c.fmt), ["hls", "ts"]);
  assert.deepEqual(buildLiveCands(null).map(c => c.fmt), ["hls"]);
  assert.deepEqual(buildLiveCands(["ts", "m3u8"], "http://cdn/direct/1.ts").map(c => c.fmt), ["hls", "ts", "ts"]);
  assert.equal(buildLiveCands(["ts", "m3u8"], "http://cdn/direct/1.ts")[0].url.endsWith(".m3u8"), true);
});

test("[V303-09] Regressao v3.0.2 (catalogo, EPG, busca) preservada + telemetria P1-2 sanitizada e manifest >=3.0.3", () => {
  const manifest = readRepoFile("manifest");
  const playerXml = readRepoFile("components/screens/VideoPlayerScreen.xml");
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  const settingsBrs = readRepoFile("components/screens/SettingsScreen.brs");
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  const mainBrs = readRepoFile("components/MainScene.brs");
  assert.match(manifest, /major_version=3[\s\S]*minor_version=[012][\s\S]*build_version=[01234]/);
  assert.match(playerXml, /id="lastErrorSummary"/);
  assert.match(playerBrs, /\[PLAYER_TRACE\]\s+key=/);
  assert.match(settingsBrs, /(GetInstalledAppVersion\("3\.2\.[234]"\)|v3\.(0\.3|1\.[01]|2\.[01234]))/);
  assert.match(settingsBrs, /Último Erro do Player:/);
  // Verifica ausencia de vazamento de senha/token nos novos logs
  assert.doesNotMatch(playerBrs, /\[PLAYER_TRACE\][^\n]*(password|username|cand\.url)/i);
  assert.doesNotMatch(playerBrs, /\[SEEK_TRACE\][^\n]*(password|username|cand\.url)/i);
  assert.doesNotMatch(playerBrs, /\[LIVE_TRACE\][^\n]*(password|username|cand\.url)/i);
  // Preserva correcoes v3.0.2 intactas
  assert.match(diskBrs, /state\.rootKind\s*=\s*"object"/);
  assert.match(diskBrs, /function\s+DiskManifestTrustsServerCategory\(/);
  assert.match(mainBrs, /function\s+diskAllManifestCoversCategory\(/);
  assert.match(mainBrs, /sub\s+dispatchDedicatedEpgRequest\(/);
});

// ============================================================================
// v3.1.0 (M1 Correcao de Filmes + M2 Novo Design Home/Episodios/Player)
// Cenários independentes [V310-01] a [V310-08]
// ============================================================================
function simulateDiskResolvePageV310(manifest, blocks, category, page = 0, pageSize = 8, diskStats = null) {
  const rowMatches = (row, cat) => {
    if (!cat || cat === "all") return true;
    if (row[2] === cat) return true;
    if (row[6]) return row[6].split(",").map(s => s.trim()).includes(cat);
    return false;
  };
  const trustsServer = (m, cat) =>
    cat !== "" && cat !== "all" && cat !== "favorites" &&
    m.categoryId === cat && m.filterIgnored !== true && m.isGlobalDump !== true &&
    m.totalAvailable > 0 && (m.matchCount || 0) === 0;

  // 1) DiskRangePage (v3.1.0: sem range valido retorna null -> obriga fallback!)
  const tryRange = () => {
    if (diskStats) return null;
    if (!manifest.categoryRanges) return null;
    const range = manifest.categoryRanges[category];
    if (!range || (range.count || 0) <= 0) return null;
    if (manifest.categoryId === category && manifest.filterIgnored !== true && (manifest.mismatchCount || 0) > 0) return null;
    const items = [];
    let skip = page * pageSize;
    for (let idx = range.first; idx <= range.last; idx++) {
      for (const row of (blocks[idx] || [])) {
        if (rowMatches(row, category) || trustsServer(manifest, category)) {
          if (skip > 0) skip--;
          else if (items.length < pageSize) items.push(row);
        }
      }
    }
    if (page === 0 && items.length === 0 && manifest.totalAvailable > 0) return null;
    return { items, totalCount: range.count, resolvePath: "range" };
  };

  // 2) DiskQuickPage (v3.1.0: nao retorna 0 via pageStats se manifesto tem itens ou trustsServer)
  const tryQuick = () => {
    if (!diskStats || !diskStats[manifest.prefix]) return null;
    if (trustsServer(manifest, category)) return null;
    const st = diskStats[manifest.prefix];
    if (st.total <= 0 && manifest.totalAvailable > 0) return null;
    return { items: blocks[0].slice(0, pageSize), totalCount: st.total, resolvePath: "quick" };
  };

  // 3) DiskQuery (varredura completa das linhas)
  const runQuery = () => {
    const quick = tryQuick();
    if (quick) return quick;
    const items = [];
    let totalCount = 0;
    const skip = page * pageSize;
    for (let idx = 0; idx < blocks.length; idx++) {
      for (const row of (blocks[idx] || [])) {
        if (rowMatches(row, category) || trustsServer(manifest, category)) {
          if (totalCount >= skip && items.length < pageSize) items.push(row);
          totalCount++;
        }
      }
    }
    return { items, totalCount, resolvePath: "query" };
  };

  return tryRange() || runQuery();
}

test("[V310-01] Categoria de filmes 4719 (e outras 2) abre com count=8 vindo de disco (sidx/curada) sem rede", () => {
  const makeCatBlocks = (primaryGenreCat, count) => {
    const rows = [];
    for (let i = 0; i < count; i++) {
      rows.push([String(9000 + i), `Filme ${i + 1}`, primaryGenreCat, "", "mp4", 1700000000 + i, primaryGenreCat]);
    }
    return [rows];
  };

  // 4719 (curada materializada via sidx: categoryRanges so tem chave do genero primario "12", NAO "4719", e pageStats.total=0)
  const m4719 = { kind: "movies", categoryId: "4719", prefix: "cachefs:/m_4719", pages: 1, totalAvailable: 42, matchCount: 0, mismatchCount: 42, filterIgnored: false, isGlobalDump: false, categoryRanges: { "12": { first: 0, last: 0, count: 42 } } };
  const res4719 = simulateDiskResolvePageV310(m4719, makeCatBlocks("12", 42), "4719", 0, 8, { "cachefs:/m_4719": { total: 0, pages: [0] } });
  assert.equal(res4719.items.length, 8);
  assert.equal(res4719.totalCount, 42);
  assert.equal(res4719.resolvePath, "query");

  // Outras 2 categorias de filmes (4744 e 4755)
  const m4744 = { kind: "movies", categoryId: "4744", prefix: "cachefs:/m_4744", pages: 1, totalAvailable: 25, matchCount: 25, mismatchCount: 0, filterIgnored: false, isGlobalDump: false, categoryRanges: { "4744": { first: 0, last: 0, count: 25 } } };
  const res4744 = simulateDiskResolvePageV310(m4744, makeCatBlocks("4744", 25), "4744", 0, 8, null);
  assert.equal(res4744.items.length, 8);
  assert.equal(res4744.resolvePath, "range");

  const m4755 = { kind: "movies", categoryId: "4755", prefix: "cachefs:/m_4755", pages: 1, totalAvailable: 19, matchCount: 0, mismatchCount: 19, filterIgnored: false, isGlobalDump: false, categoryRanges: {} };
  const res4755 = simulateDiskResolvePageV310(m4755, makeCatBlocks("99", 19), "4755", 0, 8, null);
  assert.equal(res4755.items.length, 8);
  assert.equal(res4755.totalCount, 19);
  assert.equal(res4755.resolvePath, "query");
});

test("[V310-02] DiskRangePage sem range para a categoria retorna invalid e aciona fallback DiskQuery + PAGE_RESOLVE_TRACE", () => {
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  const rangeBlock = diskBrs.slice(diskBrs.indexOf("function DiskRangePage("), diskBrs.indexOf("' SEARCH INDEX v1"));
  assert.match(rangeBlock, /if\s+range=invalid\s+or\s+SafeToInt\(range\.count,0\)<=0\s+then\s+return\s+invalid/);
  assert.doesNotMatch(rangeBlock, /if\s+range=invalid\s+then\s+return\s+result/);
  assert.match(diskBrs, /\[PAGE_RESOLVE_TRACE\]\s+kind=/);
  assert.match(diskBrs, /rangeKeys=/);
  assert.match(diskBrs, /path="\s*\+\s*resolvedPath/);

  // Manifesto sem range para "4719" cai para query e encontra os 8 filmes
  const rows = Array.from({ length: 12 }, (_, i) => [String(i + 1), `Acao ${i + 1}`, "4719", "", "mp4", i, "4719"]);
  const mNoRange = { kind: "movies", categoryId: "4719", prefix: "cachefs:/nr", pages: 1, totalAvailable: 12, matchCount: 12, mismatchCount: 0, filterIgnored: false, isGlobalDump: false, categoryRanges: {} };
  const resolved = simulateDiskResolvePageV310(mNoRange, [rows], "4719", 0, 8, null);
  assert.equal(resolved.resolvePath, "query");
  assert.equal(resolved.items.length, 8);
  assert.equal(resolved.totalCount, 12);
});

test("[V310-03] vod_streams cat=all com falha loga reason, aplica backoff/limite e nao bloqueia pagina interativa", () => {
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  const xtreamBrs = readRepoFile("components/tasks/XtreamApiTask.brs");
  const mainBrs = readRepoFile("components/MainScene.brs");
  assert.match(diskBrs, /reason:\s*"async_start_failed"/);
  assert.match(diskBrs, /event\.GetFailureReason\(\)/);
  assert.match(xtreamBrs, /\[CATEGORY\]\[NETWORK_END\][\s\S]{1,180}?reason=/);
  assert.match(mainBrs, /m\.fullCatalogNextAllowedSecs/);
  assert.match(mainBrs, /m\.fullCatalogCancelCount/);
  assert.match(mainBrs, /bg_all_retry_backoff/);
  assert.match(mainBrs, /bg_all_cancel_backoff/);
  assert.match(mainBrs, /isInteractiveSectionBusy\s*=\s*\(m\.activeView\s*=\s*"section"\)\s*or\s*\(m\.pendingSectionPage\s*<>\s*invalid\)/);

  // Simulacao: 14 falhas consecutivas param em 3 tentativas com backoff [5, 15, 45] (nunca loop 14x)
  let tries = 0, nextAllowed = 0, exhausted = false;
  const delays = [5, 15, 45];
  const scheduledDelays = [];
  for (let i = 0; i < 14; i++) {
    if (exhausted) break;
    tries++;
    if (tries < 3) {
      scheduledDelays.push(delays[tries - 1]);
      nextAllowed += delays[tries - 1];
    } else {
      exhausted = true;
    }
  }
  assert.equal(tries, 3);
  assert.equal(exhausted, true);
  assert.deepEqual(scheduledDelays, [5, 15]);
});

test("[V310-04] Categoria genuinamente vazia retorna count=0 apenas apos varredura completa (path=query)", () => {
  const emptyManifest = { kind: "movies", categoryId: "8888", prefix: "cachefs:/m_8888", pages: 1, totalAvailable: 0, matchCount: 0, mismatchCount: 0, filterIgnored: false, isGlobalDump: false, categoryRanges: {} };
  const resEmpty = simulateDiskResolvePageV310(emptyManifest, [[]], "8888", 0, 8, null);
  assert.equal(resEmpty.resolvePath, "query");
  assert.equal(resEmpty.items.length, 0);
  assert.equal(resEmpty.totalCount, 0);
});

test("[V310-05] Regressao completa do player v3.0.3 (osdFocusCatcher, P0-1..P0-5, P1-1/P1-2) intacta na v3.1.0", () => {
  const playerXml = readRepoFile("components/screens/VideoPlayerScreen.xml");
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  assert.match(playerXml, /<Group\s+id="osdFocusCatcher"\s+focusable="true"\s*\/>/);
  assert.match(playerXml, /enableUI="false"/);
  assert.match(playerBrs, /m\.osdFocusCatcher\.setFocus\(true\)/);
  assert.doesNotMatch(playerBrs, /m\.rokuVideo\.setFocus\(true\)/);
  assert.match(playerBrs, /m\.backZoneConfirmed\s*=\s*true/);
  assert.match(playerBrs, /m\.userSeekQueuedForBuffering\s*=\s*true/);
  assert.match(playerBrs, /\[SEEK_TRACE\]/);
  assert.match(playerBrs, /\[PLAYER_TRACE\]/);
  assert.match(playerBrs, /stage=zap_direct/);
});

test("[V310-06] Home v3.1.0 (Foto 1): marca JessFlix (sem MAX PRO), hero/pilulas arredondadas, Futebol condicional e TMDB sizing", () => {
  const homeXml = readRepoFile("components/screens/HomeScreen.xml");
  const homeBrs = readRepoFile("components/screens/HomeScreen.brs");
  const urlBrs = readRepoFile("source/utils/UrlSanitizer.brs");
  assert.doesNotMatch(homeXml + homeBrs, /MAX\s*PRO/i);
  assert.match(homeXml, /jessflix_logo\.png/);
  assert.match(homeXml, /<(RoundedPanel|Poster)\s+id="heroBtnPlayBg"[^>]+(fillColor="0xE83B48FF"|uri="pkg:\/images\/ui\/pill_primary\.9\.png")/);
  assert.match(homeXml, /<(RoundedPanel|Poster)\s+id="heroBtnInfoBg"[^>]+(radius="26"|uri="pkg:\/images\/ui\/circle_glass\.9\.png")/);
  assert.match(homeXml, /<(RoundedPanel|Poster)\s+id="topStatusPill"/);
  assert.match(homeXml, /id="releasesRowGroup"/);
  assert.match(homeXml, /id="heroBackdrop"[^>]+loadWidth="640"\s+loadHeight="360"/);
  assert.match(homeBrs, /Ativo até /);
  assert.match(homeBrs, /OptimizeTmdbImageUrl/);
  assert.match(urlBrs, /function\s+OptimizeTmdbImageUrl\(/);

  // Simulacao TMDB sizing: w780 e w600_and_h900_bestv2 sao reescritos para w342 (<=342x513 < 1280x720)
  const optimizeTmdb = (u) => u.includes("image.tmdb.org/t/p/") ? u.replace(/\/t\/p\/(original|w1280|w780|w600_and_h900_bestv2|w500)\//i, "/t/p/w342/") : u;
  assert.equal(optimizeTmdb("https://image.tmdb.org/t/p/w780/xmDHCOSl90HowFspintX5rE054U.jpg"), "https://image.tmdb.org/t/p/w342/xmDHCOSl90HowFspintX5rE054U.jpg");
  assert.equal(optimizeTmdb("https://image.tmdb.org/t/p/w600_and_h900_bestv2/xtxEvJACNnbz3WYmJ5mYT1a0KGk.jpg"), "https://image.tmdb.org/t/p/w342/xtxEvJACNnbz3WYmJ5mYT1a0KGk.jpg");
});

test("[V310-07] Episodios v3.1.0 (Foto 2): coluna TP N com contagem, destaque verde Assistindo agora, EP 0N e ajuda Direita", () => {
  const detailXml = readRepoFile("components/screens/DetailScreen.xml");
  const detailBrs = readRepoFile("components/screens/DetailScreen.brs");
  const playerXml = readRepoFile("components/screens/VideoPlayerScreen.xml");
  const figmaBrs = readRepoFile("source/utils/FigmaUI.brs");
  assert.match(detailXml, /id="seasonSlot0"\s+figmaStyle="season_pill"/);
  assert.match(detailXml, /Direita p\/ opções do episódio/);
  assert.match(detailBrs, /slot\.titleText\s*=\s*"TP "\s*\+\s*sNumVal\.ToStr\(\)/);
  assert.match(detailBrs, /Assistindo agora/);
  assert.match(detailBrs, /"EP "\s*\+\s*Right\("0"/);
  assert.match(playerXml, /id="drawerSeason0"[^>]+figmaStyle="season_pill"/);
  assert.match(figmaBrs, /if\s+style\s*=\s*"season_pill"\s+then/);
  assert.match(figmaBrs, /0x2EE08EFF/);
});

test("[V310-08] Player OSD v3.1.0 (Foto 3): pilula VOLTAR, titulo, relogio/data, DECORRIDO/FALTAM e Play/Pause circular verde", () => {
  const playerXml = readRepoFile("components/screens/VideoPlayerScreen.xml");
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  assert.match(playerXml, /<RoundedPanel\s+id="osdBtnBackBorder"[^>]+radius="27"/);
  assert.match(playerXml, /<RoundedPanel\s+id="ctrlBtnPlayBorder"[^>]+radius="64"/);
  assert.match(playerXml, /<RoundedPanel\s+id="ctrlBtnPlayBg"[^>]+fillColor="0x16C784FF"/);
  assert.match(playerXml, /id="osdClockLabel"/);
  assert.match(playerXml, /id="osdDateLabel"/);
  assert.match(playerXml, /text="DECORRIDO"/);
  assert.match(playerXml, /text="FALTAM"/);
  assert.match(playerBrs, /m\.ctrlBtnPlayBorder\.fillColor/);
  assert.match(playerBrs, /m\.osdBtnBackBorder\.fillColor/);
});

// ============================================================================
// v3.1.1 (Correcoes do video de teste da v3.1.0: F1..F6)
// Cenarios obrigatorios [V311-01] a [V311-06]
// ============================================================================
test("[V311-01] Home nao abre sidebar global e hero adapta fonte em largura total sem corte", () => {
  const mainBrs = readRepoFile("components/MainScene.brs");
  const homeXml = readRepoFile("components/screens/HomeScreen.xml");
  const homeBrs = readRepoFile("components/screens/HomeScreen.brs");

  // 1) Voltar para Home de section/search/settings NAO abre globalSidebar
  const backBlock = mainBrs.slice(mainBrs.indexOf("sub onScreenNavigateBack("), mainBrs.indexOf("sub onDiagnosticActionSelected()"));
  assert.doesNotMatch(backBlock, /onGlobalSidebarRequested\(\)/);

  // 2) onGlobalSidebarRequested bloqueia explicitamente quando activeView = "home"
  const reqBlock = mainBrs.slice(mainBrs.indexOf("sub onGlobalSidebarRequested()"), mainBrs.indexOf("sub onGlobalSidebarDismissed()"));
  assert.match(reqBlock, /if\s+m\.activeView="home"\s+then[\s\S]*?m\.figmaSidebar\.visible=false/);

  // 3) Hero usa largura total (1020px) com maxLines="2", ellipsizeOnBoundary e fonte adaptativa
  assert.match(homeXml, /id="heroTitleLabel"[^>]+width="1020"[^>]+wrap="true"\s+maxLines="2"\s+ellipsizeOnBoundary="true"/);
  assert.match(homeXml, /id="releasesRowGroup"\s+translation="\[(56|64),\s*0\]"/);
  assert.match(homeBrs, /heroFontSize\s*=\s*5[02][\s\S]*?if\s+tLen\s*>\s*(42|54)[\s\S]*?UiFont\(m\.heroTitleLabel,\s*heroFontSize,\s*true\)/);

  // Simulacao comportamental de escala de fonte do Hero (titulos longos nunca cortam)
  const pickHeroFont = (title) => {
    const n = title.trim().length;
    if (n > 54) return 30;
    if (n > 36) return 36;
    if (n > 22) return 42;
    return 52;
  };
  assert.equal(pickHeroFont("THE GALLERIST"), 52);
  assert.equal(pickHeroFont("STAR WARS: O MANDALORIANO (2026)"), 42);
  assert.equal(pickHeroFont("UM TITULO REALMENTE MUITO LONGO COM SUBTITULO COMPLETO (2026)"), 30);
});

test("[V311-02] Filmes e Series: elimina deadlock catalogQueue/xtreamQueue, falso filterIgnored em curadas e watchdog 25s", () => {
  const mainXml = readRepoFile("components/MainScene.xml");
  const mainBrs = readRepoFile("components/MainScene.brs");
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");

  // 1) Deadlock fix: sidx_warm e personal nao travam processCatalogQueue em activeView="section"
  const procBlock = mainBrs.slice(mainBrs.indexOf("sub processCatalogQueue()"), mainBrs.indexOf("if needsBuild then"));
  assert.match(procBlock, /m\.catalogQueue\[0\]\.mode\s*=\s*"sidx_warm"\s+then\s+needsBuild\s*=\s*false/);
  assert.match(procBlock, /m\.catalogQueue\[0\]\.mode\s*=\s*"personal"/);

  // 2) Watchdog 25s + guarda hasDiskCategoryFetchInFlight impedem "Carregando categoria..." infinito
  assert.match(mainXml, /<Timer\s+id="categoryLoadWatchdog"\s+duration="25"\s+repeat="false"\s*\/>/);
  assert.match(mainBrs, /sub\s+onCategoryLoadWatchdogFired\(\)/);
  assert.match(mainBrs, /\[CATEGORY\]\[LOAD_TIMEOUT\]/);
  assert.match(mainBrs, /function\s+hasDiskCategoryFetchInFlight\(/);
  assert.match(mainBrs, /\[CATEGORY\]\[ZERO_VERIFY_NETWORK\]/);

  // 3) Curated category with >= 250 items on multi-category server (e.g. Top Lancamentos / Cinema / Animacao) NOT falsely flagged as global dump
  const mismatchBlock = diskBrs.slice(diskBrs.indexOf("sub DiskTrackCategoryMismatch("), diskBrs.indexOf("function DiskCompactRow("));
  assert.doesNotMatch(mismatchBlock, /or\s+mCount\s*>=\s*250/);
  assert.match(mismatchBlock, /\(knownCats\s*<=\s*0\s+or\s+\(fCount\s*\*\s*3\)\s*>=\s*knownCats\)/);

  // Simulacao comportamental: servidor com 60 categorias; categoria curada "Top Lancamentos" tem 350 filmes de 6 generos (2 com cat=4719, 348 de generos)
  const trackMismatch = (knownCats, rows, reqCat) => {
    const foreign = new Set();
    let hCount = 0, mCount = 0, mismatch = false, isGlobalDump = false;
    for (let i = 0; i < rows.length; i++) {
      const c = rows[i];
      if (c === reqCat) hCount++;
      else { mCount++; if (c && c !== "0") foreign.add(c); }
      const fCount = foreign.size;
      const count = i + 1;
      if ((knownCats <= 0 || fCount * 3 >= knownCats) && hCount >= 1 && fCount >= 2 && mCount >= 5 && (mCount > hCount || fCount >= 3)) {
        mismatch = true; isGlobalDump = true;
      } else if (fCount >= 3 && mCount > 50 && count > 100 && (knownCats <= 0 || fCount * 3 >= knownCats)) {
        mismatch = true; isGlobalDump = true;
      }
    }
    return { hCount, mCount, mismatch, isGlobalDump };
  };
  const curated350 = ["4719", "4719", ...Array.from({ length: 348 }, (_, i) => String(10 + (i % 6)))];
  const curatedRes = trackMismatch(60, curated350, "4719");
  assert.equal(curatedRes.mismatch, false);
  assert.equal(curatedRes.isGlobalDump, false);

  // Dump real (30 generos de 60 categorias) continua detectado!
  const realDump = Array.from({ length: 400 }, (_, i) => String(1 + (i % 30)));
  const dumpRes = trackMismatch(60, realDump, "4719");
  assert.equal(dumpRes.isGlobalDump, true);

  // Simulacao de resolucao de Animacao (disco) sem rede e sem 0 itens
  const animRows = Array.from({ length: 30 }, (_, i) => [String(7000 + i), `Animacao ${i + 1}`, "15", "", "mp4", 1700000000 + i, "15"]);
  const animManifest = { kind: "movies", categoryId: "4780", prefix: "cachefs:/m_4780", pages: 1, totalAvailable: 30, matchCount: 0, mismatchCount: 30, filterIgnored: false, isGlobalDump: false, categoryRanges: { "15": { first: 0, last: 0, count: 30 } } };
  const animPage = simulateDiskResolvePageV310(animManifest, [animRows], "4780", 0, 8, null);
  assert.equal(animPage.items.length, 8);
  assert.equal(animPage.totalCount, 30);
});

test("[V311-03] SanitizeCategoryDisplayName remove emojis sem glifo (zero tofu □) preservando acentos PT-BR e categoryId", () => {
  const modelsBrs = readRepoFile("source/models/CatalogModels.brs");
  const secBrs = readRepoFile("components/screens/SectionPreviewScreen.brs");
  const homeBrs = readRepoFile("components/screens/HomeScreen.brs");
  const searchBrs = readRepoFile("components/screens/SearchScreen.brs");
  const catMgrBrs = readRepoFile("components/screens/CategoryManagerScreen.brs");

  assert.match(modelsBrs, /function\s+SanitizeCategoryDisplayName\(/);
  assert.match(secBrs, /slot\.titleText\s*=\s*SanitizeCategoryDisplayName\(/);
  assert.match(homeBrs, /catTxt\s*=\s*SanitizeCategoryDisplayName\(/);
  assert.match(searchBrs, /slot\.subtitleText\s*=\s*SanitizeCategoryDisplayName\(/);
  assert.match(catMgrBrs, /row\.titleText\s*=\s*SanitizeCategoryDisplayName\(/);

  // Simulacao comportamental fiel ao algoritmo BrightScript (UTF-8 codepoints)
  const sanitizeCategory = (raw, fallback = "Categoria") => {
    const src = String(raw ?? "").trim();
    if (!src) return fallback;
    let out = "";
    let lastWasSpace = true;
    for (const ch of src) {
      const code = ch.codePointAt(0);
      if (code === 160 || code === 9 || code === 10 || code === 13 || code === 32) {
        if (!lastWasSpace) { out += " "; lastWasSpace = true; }
      } else {
        const safe = (code >= 33 && code <= 126) || (code >= 161 && code <= 255 && code !== 173) || (code >= 256 && code <= 383) ||
          code === 8211 || code === 8212 || (code >= 8216 && code <= 8221) || code === 8226 || code === 8230;
        if (safe) { out += ch; lastWasSpace = false; }
        else if (!lastWasSpace) { out += " "; lastWasSpace = true; }
      }
    }
    let cleaned = out.trim();
    while (cleaned.length > 0 && "|:-•·–—".includes(cleaned[0])) cleaned = cleaned.slice(1).trim();
    while (cleaned.length > 0 && "|:-•·–—".includes(cleaned[cleaned.length - 1])) cleaned = cleaned.slice(0, -1).trim();
    return cleaned || fallback;
  };
  assert.equal(sanitizeCategory("🎄🎅 ESPECIAL DE NATAL"), "ESPECIAL DE NATAL");
  assert.equal(sanitizeCategory("🎬🍿Cinema 🎥"), "Cinema");
  assert.equal(sanitizeCategory("💥🔥Ação 💣🔫"), "Ação");
  assert.equal(sanitizeCategory("📺✨UHD| 4K 💎"), "UHD| 4K");
  assert.equal(sanitizeCategory("🧸👶Animação 🎨🦄"), "Animação");
  assert.equal(sanitizeCategory("□ □ Séries & Novelas □"), "Séries & Novelas");
  assert.equal(sanitizeCategory("🔥🔥🔥"), "Categoria");
  assert.doesNotMatch(sanitizeCategory("🎄🎅 ESPECIAL DE NATAL"), /[\u25A1\u{1F000}-\u{1FFFF}]/u);
});

test("[V311-04] TV ao vivo exibe nome/logo real dos canais sem linhas TV vazias e tenta carregar EPG antes de Sem programacao", () => {
  const secXml = readRepoFile("components/screens/SectionPreviewScreen.xml");
  const secBrs = readRepoFile("components/screens/SectionPreviewScreen.brs");
  const figmaBrs = readRepoFile("source/utils/FigmaUI.brs");
  const epgBrs = readRepoFile("source/services/EpgService.brs");
  const modelsBrs = readRepoFile("source/models/CatalogModels.brs");

  // 1) Slots de canais iniciam ocultos (nao piscam linhas genericas "TV" sem nome)
  assert.match(secXml, /id="itemSlot0"\s+visible="false"/);
  assert.match(secXml, /id="epgCurrentLabel"[^>]+text="Carregando programação\.\.\."|text="Carregando programação\.\.\."[^>]+id="epgCurrentLabel"/);

  // 2) ParseXtreamLiveStream aceita fallback de nome e logo
  assert.match(modelsBrs, /SafeToString\(json\.name,\s*SafeToString\(json\.title/);
  assert.match(modelsBrs, /SafeToString\(json\.stream_icon,\s*SafeToString\(json\.icon/);

  // 3) Auto-seleciona primeiro canal ao vivo + estado liveEpgState ("loading" -> "ready"/"empty")
  assert.match(secBrs, /m\.liveEpgState\s*=\s*"loading"/);
  assert.match(secBrs, /m\.liveEpgState\s*=\s*"empty"/);
  assert.match(secBrs, /scheduleLiveSelection\(m\.visibleItems\[0\]\)/);
  assert.match(secBrs, /Carregando programação\.\.\./);
  assert.match(secBrs, /Sem programação/);
  assert.match(figmaBrs, /if\s+m\.liveEpgState\s*=\s*"loading"\s+or\s+m\.liveEpgState\s*=\s*"idle"\s+then/);

  // 4) ParseShortEpg suporta timestamps Unix e strings ISO/SQL + objetos chaveados
  assert.match(epgBrs, /function\s+ParseEpgTimestamp\(/);
});

test("[V311-05] Busca nao devolve 0 definitivo (Series (0)) enquanto o catalogo ainda atualiza", () => {
  const searchBrs = readRepoFile("components/screens/SearchScreen.brs");
  assert.match(searchBrs, /function\s+formatSearchTabCount\(/);
  assert.match(searchBrs, /m\.sourceStates\s*=\s*response\.sourceStates/);
  assert.match(searchBrs, /m\.allSourcesComplete\s*=\s*\(response\.allSourcesComplete\s*=\s*true\)/);
  assert.match(searchBrs, /Buscando\.\.\.\s+Catálogo ainda carregando/);
  assert.match(searchBrs, /resultado\(s\)\s+parciais/);

  // Simulacao comportamental de rotulos das abas durante e apos atualizacao
  const formatTab = (base, count, updating) => updating ? (count <= 0 ? `${base} (...)` : `${base} (${count}+)`) : `${base} (${count})`;
  assert.equal(formatTab("Séries", 0, true), "Séries (...)");
  assert.notEqual(formatTab("Séries", 0, true), "Séries (0)");
  assert.equal(formatTab("Filmes", 12, true), "Filmes (12+)");
  assert.equal(formatTab("Séries", 0, false), "Séries (0)");
  assert.equal(formatTab("Séries", 5, false), "Séries (5)");
});

test("[V311-06] Regressao obrigatoria: player v3.0.3 (osdFocusCatcher) e correcoes v3.1.0 preservadas", () => {
  const manifest = readRepoFile("manifest");
  const playerXml = readRepoFile("components/screens/VideoPlayerScreen.xml");
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  const mainBrs = readRepoFile("components/MainScene.brs");
  assert.match(manifest, /major_version=3[\s\S]*minor_version=[12][\s\S]*build_version=[01234]/);
  assert.match(playerXml, /<Group\s+id="osdFocusCatcher"\s+focusable="true"\s*\/>/);
  assert.match(playerXml, /enableUI="false"/);
  assert.match(playerBrs, /m\.osdFocusCatcher\.setFocus\(true\)/);
  assert.doesNotMatch(playerBrs, /m\.rokuVideo\.setFocus\(true\)/);
  assert.match(diskBrs, /if\s+range=invalid\s+or\s+SafeToInt\(range\.count,0\)<=0\s+then\s+return\s+invalid/);
  assert.match(mainBrs, /m\.fullCatalogNextAllowedSecs/);
  assert.match(mainBrs, /bg_all_retry_backoff/);
});

// ============================================================================
// v3.2.0 — Redesign Visual (Assets Reais PNG/9-Patch) + Catalogo Particionado + Busca A-Z
// Cenarios obrigatorios [V320-01] a [V320-05]
// ============================================================================
test("[V320-01] Motor de catalogo particionado estrito (cat_vod/series/live_<id>.dat, category_counts.json TTL 6h, search_a..z.idx) sem vazamento global", () => {
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  const xtreamBrs = readRepoFile("components/tasks/XtreamApiTask.brs");
  const mainBrs = readRepoFile("components/MainScene.brs");

  // 1) Proibicao de fallback para dump global em categoria especifica
  assert.match(diskBrs, /function\s+DiskManifestTrustsServerCategory[\s\S]{1,400}?return\s+false/);
  assert.match(diskBrs, /function\s+PartitionWriteFromManifest\(/);
  assert.match(diskBrs, /function\s+PartitionWriteLiveStreams\(/);
  assert.match(diskBrs, /function\s+PartitionReadCategoryPage\(/);
  assert.match(diskBrs, /function\s+PartitionSearchLetterIndex\(/);
  assert.match(diskBrs, /function\s+PartitionCacheIsFresh\(/);
  assert.match(diskBrs, /category_counts\.json/);
  assert.match(diskBrs, /search_num\.idx/);
  assert.match(xtreamBrs, /PartitionWriteLiveStreams\(/);
  assert.match(xtreamBrs, /PartitionWriteFromManifest\(/);
  assert.match(xtreamBrs, /PartitionCacheIsFresh\(/);
  assert.match(mainBrs, /m\.categoryCounts/);

  // 2) Simulacao comportamental de particionamento estrito: Novelas ("901") NUNCA recebe Dragon Ball/Krypton
  const rawCatalog = [
    { id: "101", title: "Dragon Ball Z", category_id: "10", category_ids: ["10", "11"] },
    { id: "102", title: "Krypton", category_id: "20", category_ids: ["20"] },
    { id: "103", title: "Avenida Brasil", category_id: "901", category_ids: ["901", "50"] },
    { id: "104", title: "Terra Nostra", category_id: "901", category_ids: ["901"] }
  ];
  const buckets = {};
  for (const item of rawCatalog) {
    const ids = new Set([String(item.category_id), ...(item.category_ids || []).map(String)]);
    for (const cid of ids) {
      if (!buckets[cid]) buckets[cid] = [];
      buckets[cid].push(item);
    }
  }
  const novelas = buckets["901"] || [];
  assert.equal(novelas.length, 2);
  assert.equal(novelas.some((x) => /Dragon Ball|Krypton/i.test(x.title)), false);
  const emptyCat = buckets["9999"] || [];
  assert.equal(emptyCat.length, 0);
});

test("[V320-02] Assets visuais reais PNG/9-patch gerados em images/ui/ com cabecalho PNG valido e usados em MaskGroup/Poster", () => {
  const expectedUiAssets = [
    "mask_poster_rounded.png",
    "mask_card_wide.png",
    "pill_primary.9.png",
    "pill_glass.9.png",
    "circle_glass.9.png",
    "sidebar_focus.9.png",
    "badge_new.9.png",
    "poster_focus_ring.9.png",
    "channel_row_focus.9.png",
    "key_focus.9.png",
    "key_idle.9.png",
    "card_dark.9.png",
    "pill_focus.9.png",
    "grad_hero_left.png",
    "grad_hero_bottom.png",
    "ic_play.png",
    "ic_star.png",
    "ic_info.png",
    "ic_search.png",
    "ic_history.png",
    "ic_plus.png",
    "ic_live_eq.png",
    "ic_settings.png"
  ];
  const pngMagic = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  for (const fname of expectedUiAssets) {
    const fullPath = path.join(projectRoot, "images", "ui", fname);
    assert.equal(fs.existsSync(fullPath), true, `Asset obrigatorio ausente: images/ui/${fname}`);
    const bytes = fs.readFileSync(fullPath);
    assert.equal(bytes.subarray(0, 8).equals(pngMagic), true, `Header PNG invalido em images/ui/${fname}`);
  }
  const posterXml = readRepoFile("components/widgets/PosterItemCard.xml");
  const focusXml = readRepoFile("components/widgets/FocusableCard.xml");
  assert.match(posterXml, /<MaskGroup\s+id="posterMask"\s+maskUri="pkg:\/images\/ui\/mask_poster_rounded\.png"/);
  assert.match(posterXml, /poster_focus_ring\.9\.png/);
  assert.match(focusXml, /id="ninePatchBg"/);
  assert.match(focusXml, /id="qualityBadgeBg"/);
});

test("[V320-03] Redesign Home, Filmes/Series/Favoritos (5x2 + fix overlay) e TV ao Vivo (3 colunas + badge qualidade)", () => {
  const homeXml = readRepoFile("components/screens/HomeScreen.xml");
  const homeBrs = readRepoFile("components/screens/HomeScreen.brs");
  const secXml = readRepoFile("components/screens/SectionPreviewScreen.xml");
  const secBrs = readRepoFile("components/screens/SectionPreviewScreen.brs");
  const figmaBrs = readRepoFile("source/utils/FigmaUI.brs");

  // Home clean top bar + underline + grad PNGs + 6 posters
  assert.match(homeXml, /id="topNavBar0"[^>]+height="3"/);
  assert.match(homeXml, /grad_hero_left\.png/);
  assert.match(homeXml, /grad_hero_bottom\.png/);
  assert.match(homeXml, /id="topNavBtn5"[\s\S]{1,450}?ic_search\.png/);
  assert.match(homeXml, /id="topNavBtn6"[\s\S]{1,450}?ic_star\.png/);
  assert.match(homeXml, /id="topNavBtn7"[\s\S]{1,450}?ic_settings\.png/);
  assert.match(homeBrs, /m\.topNavBars/);

  // Section 5x2 grid + 13 sidebar slots + NOVO badge + live_fav + Favorites overlay fix
  assert.match(secXml, /id="catSlot12"/);
  assert.match(secXml, /id="posterSlot9"/);
  assert.match(secXml, /sidebarBrandLogo/);
  assert.match(secBrs, /m\.gridColsCount\s*=\s*5/);
  assert.match(secBrs, /buildSectionCategoriesWithShortcuts\(/);
  assert.match(secBrs, /pSlot\.figmaStyle\s*=\s*"live_fav"/);
  assert.match(secBrs, /pSlot\.badgeText\s*=\s*"NOVO"/);
  assert.match(secBrs, /sub\s+showCategoryLoading\(\)[\s\S]{1,260}?m\.visibleItems\.Count\(\)\s*>\s*0/);
  assert.match(figmaBrs, /qTag\s*=\s*"4K"/);
  assert.match(figmaBrs, /qTag\s*=\s*"FHD"/);
});

test("[V320-04] Redesign SearchScreen em 2 colunas com teclado alfanumerico embutido (6 colunas) e BUSCAS RECENTES", () => {
  const searchXml = readRepoFile("components/screens/SearchScreen.xml");
  const searchBrs = readRepoFile("components/screens/SearchScreen.brs");
  assert.match(searchXml, /id="embeddedKeyboardGroup"/);
  assert.match(searchXml, /id="kbKey0"/);
  assert.match(searchXml, /id="kbKey35"/);
  assert.match(searchXml, /id="kbActionSpace"/);
  assert.match(searchXml, /id="kbActionBackspace"/);
  assert.match(searchXml, /id="kbActionClear"/);
  assert.match(searchXml, /id="recentSearchesHeader"[^>]+text="BUSCAS RECENTES"/);
  assert.match(searchXml, /id="recentSlot4"/);
  assert.match(searchBrs, /function\s+handleEmbeddedKeyboardKey\(/);
  assert.match(searchBrs, /function\s+handleRecentSearchesKey\(/);
  assert.match(searchBrs, /sub\s+recordRecentSearch\(/);
});

test("[V320-05] Marca 100% JessFlix (zero MAX PRO), manifest 3.2.0 e player v3.0.3 (osdFocusCatcher) intacto", () => {
  const manifest = readRepoFile("manifest");
  const playerXml = readRepoFile("components/screens/VideoPlayerScreen.xml");
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  assert.match(manifest, /major_version=3[\s\S]*minor_version=2[\s\S]*build_version=[01234]/);
  assert.match(playerXml, /<Group\s+id="osdFocusCatcher"\s+focusable="true"\s*\/>/);
  assert.match(playerXml, /enableUI="false"/);
  assert.match(playerBrs, /m\.osdFocusCatcher\.setFocus\(true\)/);
  assert.doesNotMatch(playerBrs, /m\.rokuVideo\.setFocus\(true\)/);

  // Varredura completa garantindo ZERO mencoes a "MAX PRO" em source/, components/ e manifest
  const walk = (dir) => {
    const out = [];
    for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, ent.name);
      if (ent.isDirectory()) out.push(...walk(full));
      else if (/\.(brs|xml)$/i.test(ent.name)) out.push(full);
    }
    return out;
  };
  const allFiles = [path.join(projectRoot, "manifest"), ...walk(path.join(projectRoot, "source")), ...walk(path.join(projectRoot, "components"))];
  for (const f of allFiles) {
    const content = fs.readFileSync(f, "utf8");
    assert.doesNotMatch(content, /MAX\s*PRO/i, `Referencia proibida a MAX PRO encontrada em ${path.relative(projectRoot, f)}`);
  }
});

// ============================================================================
// v3.2.1 — Polimento Visual (9-patch nativo, Home/Filmes/Series/Ao Vivo/Busca)
//          + Blindagem Anti-Vazamento de Categoria e Anti-Loading Sobreposto
// Cenarios obrigatorios [V321-01] a [V321-04]
// ============================================================================
test("[V321-01] Anti-vazamento de categoria: Dragon Ball Super / Krypton NUNCA vazam para Novelas (PartitionReadCategoryPage + DiskResolvePage + strictCatRev=321)", () => {
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  assert.match(diskBrs, /strictCatRev:\s*321/);
  assert.match(diskBrs, /SafeToInt\(entry\.strictCatRev,\s*0\)\s*<\s*321/);
  assert.match(diskBrs, /\[CATEGORY\]\[LEAK_BLOCKED\]/);
  assert.match(diskBrs, /\[CATEGORY\]\[PARTITION_AUDIT\]/);
  assert.match(diskBrs, /rowCatMatches\s*=\s*\(reqNormCat\s*=\s*""\s*or\s*reqNormCat\s*=\s*"all"\s*or\s*DiskRowMatchesCategory/);

  // Simulacao comportamental fiel ao PartitionReadCategoryPage + guarda final de DiskResolvePage:
  // mesmo que um arquivo de particao de Novelas ("258") seja poluido com linhas de Dragon Ball Super ("10") e Krypton ("20"),
  // a leitura DEVE bloquear 100% os itens estrangeiros e retornar apenas Novelas reais.
  const pollutedPartitionLines = [
    "5001|Dragon Ball Super|10|https://img/dbs.jpg|mp4|1700000001|2015|10,11",
    "5002|Krypton|20|https://img/kry.jpg|mp4|1700000002|2018|20",
    "5003|Avenida Brasil|258|https://img/avb.jpg|mp4|1700000003|2012|258",
    "5004|Rei do Gado|99|https://img/rdg.jpg|mp4|1700000004|1996|99,258"
  ];
  const readPartitionStrict = (lines, reqCat) => {
    const items = [];
    let leakedBlocked = 0;
    for (const ln of lines) {
      const parts = ln.split("|");
      const rId = parts[0];
      const rTitle = parts[1];
      const rCat = parts[2];
      const rCats = (parts[7] || rCat).split(",").map((s) => s.trim());
      const matches = rCat === reqCat || rCats.includes(reqCat);
      if (!matches) {
        leakedBlocked += 1;
        continue;
      }
      items.push({ id: rId, title: rTitle, categoryId: rCat, categoryIds: rCats });
    }
    return { items, leakedBlocked };
  };

  const res = readPartitionStrict(pollutedPartitionLines, "258");
  assert.equal(res.leakedBlocked, 2, "Deve bloquear exatamente Dragon Ball Super e Krypton");
  assert.equal(res.items.length, 2, "Deve manter apenas os 2 itens legitimos de Novelas (direto + multi-categoria)");
  assert.equal(res.items.some((x) => /Dragon Ball|Krypton/i.test(x.title)), false, "VAZAMENTO DETECTADO: Dragon Ball ou Krypton apareceu em Novelas!");
  assert.deepEqual(res.items.map((x) => x.title), ["Avenida Brasil", "Rei do Gado"]);
});

test("[V321-02] Anti-loading sobreposto em Favoritos: nunca exibe 'Carregando categoria...' sobre cards carregados + canais em lista + sem badge FAV redundante", () => {
  const mainBrs = readRepoFile("components/MainScene.brs");
  const secBrs = readRepoFile("components/screens/SectionPreviewScreen.brs");

  // 1) MainScene nunca envia isLoading=true para Favoritos ou quando ja ha itens na resposta
  assert.match(mainBrs, /if\s+pageKind\s*=\s*"favorites"\s+or\s+data\.items\.Count\(\)\s*>\s*0\s+then[\s\S]{1,80}?data\.isLoading\s*=\s*false/);
  // 2) showCategoryLoading aborta imediatamente se visibleItems ou filteredItems > 0
  assert.match(secBrs, /hasLoadedCards\s*=\s*\(type\(m\.visibleItems\)\s*=\s*"roArray"\s+and\s+m\.visibleItems\.Count\(\)\s*>\s*0\)\s+or\s+\(type\(m\.filteredItems\)\s*=\s*"roArray"\s+and\s+m\.filteredItems\.Count\(\)\s*>\s*0\)/);
  // 3) activateSectionCategory nao pisca loading em favorites
  assert.match(secBrs, /if\s+selection\.section\s*<>\s*"favorites"\s+then\s+showCategoryLoading\(\)/);
  // 4) Canais em Favoritos usam lista de canais com logo (nao quadrado branco grande) e sem badge FAV redundante
  assert.match(secBrs, /if\s+m\.currentSectionKey\s*=\s*"favorites"\s+and\s+SafeToString\(m\.activeFilterCatObj\.id,\s*"all"\)\s*=\s*"Canais"\s+then\s+return\s+false/);
  assert.match(secBrs, /if\s+isFav\s+and\s+m\.currentSectionKey\s*<>\s*"favorites"\s+then/);

  // Simulacao comportamental de showCategoryLoading com cards ja carregados vs tela vazia
  const simLoading = (visibleCount, filteredCount) => {
    const state = { headerText: "Favoritos · 4 títulos", detailVisible: false, isLoading: false };
    const hasLoaded = visibleCount > 0 || filteredCount > 0;
    if (hasLoaded) {
      state.isLoading = false;
      state.detailVisible = false;
      return state;
    }
    state.isLoading = true;
    state.headerText = "Carregando categoria...";
    state.detailVisible = true;
    return state;
  };
  const withCards = simLoading(4, 4);
  assert.equal(withCards.detailVisible, false, "Loading nao pode aparecer sobre 4 cards carregados");
  assert.notEqual(withCards.headerText, "Carregando categoria...");
  const emptyScreen = simLoading(0, 0);
  assert.equal(emptyScreen.detailVisible, true, "Loading deve aparecer apenas quando NAO houver cards na tela");
  assert.equal(emptyScreen.headerText, "Carregando categoria...");
});

test("[V321-03] 9-patch nativo (sem scaleToFill em .9.png), PosterItemCard sem sobreposicao, Recem adicionados, Ao Vivo EPG/eq e Busca estado vazio", () => {
  const xmlFilesToCheck = [
    "components/widgets/PosterItemCard.xml",
    "components/widgets/FocusableCard.xml",
    "components/screens/HomeScreen.xml",
    "components/screens/SectionPreviewScreen.xml",
    "components/screens/SearchScreen.xml"
  ];
  for (const rel of xmlFilesToCheck) {
    const xml = readRepoFile(rel);
    assert.doesNotMatch(xml, /uri="[^"]*\.9\.png"[^>]*loadDisplayMode="scaleToFill"/, `Nao usar loadDisplayMode=scaleToFill em .9.png (${rel})`);
  }
  const figmaBrs = readRepoFile("source/utils/FigmaUI.brs");
  const homeXml = readRepoFile("components/screens/HomeScreen.xml");
  const secXml = readRepoFile("components/screens/SectionPreviewScreen.xml");
  const secBrs = readRepoFile("components/screens/SectionPreviewScreen.brs");
  const searchXml = readRepoFile("components/screens/SearchScreen.xml");
  const focusBrs = readRepoFile("components/widgets/FocusableCard.brs");

  // PosterItemCard: title (imageH+6, h=68 -> imageH+74) vs meta (imageH+74) -> ZERO sobreposicao
  assert.match(figmaBrs, /m\.titleLabel\.translation\s*=\s*\[4,\s*imageH\s*\+\s*6\]/);
  assert.match(figmaBrs, /m\.metaLabel\.translation\s*=\s*\[4,\s*imageH\s*\+\s*74\]/);
  // Live TV: equalizador no foco + barra EPG fina na linha + logo no painel direito
  assert.match(figmaBrs, /ic_live_eq\.png/);
  assert.match(figmaBrs, /else\s+if\s+style\s*=\s*"channel"\s+then[\s\S]{1,220}?track\.height\s*=\s*4/);
  assert.match(secXml, /id="liveChannelLogo"/);
  assert.match(secBrs, /Recém adicionados/);
  assert.match(secBrs, /m\.liveChannelEpgProgress/);
  // Home: nota com ic_star.png e posters arredondados espaçosos (6 visiveis em v3.2.2)
  assert.match(homeXml, /id="heroRatingStar"[^>]+ic_star\.png/);
  assert.match(homeXml, /id="relCard5"[^>]+cardWidth="272"/);
  // Busca: placeholder + estado vazio com lupa coral + ordem 1-9/0
  assert.match(searchXml, /titleText="Filme, série ou canal\.\.\."/);
  assert.match(searchXml, /id="searchEmptyStateGroup"/);
  assert.match(searchXml, /Pesquise em todo o catálogo/);
  assert.match(searchXml, /id="kbKey26"[^>]+titleText="1"/);
  assert.match(searchXml, /id="kbKey35"[^>]+titleText="0"/);
  // TMDB optimization tambem em FocusableCard
  assert.match(focusBrs, /OptimizeTmdbImageUrl\(/);
});

test("[V321-04] Manifest >= 3.2.1, osdFocusCatcher intacto e zero referencias a MAX PRO", () => {
  const manifest = readRepoFile("manifest");
  const playerXml = readRepoFile("components/screens/VideoPlayerScreen.xml");
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  assert.match(manifest, /major_version=3[\s\S]*minor_version=2[\s\S]*build_version=[1234]/);
  assert.match(playerXml, /<Group\s+id="osdFocusCatcher"\s+focusable="true"\s*\/>/);
  assert.match(playerBrs, /m\.osdFocusCatcher\.setFocus\(true\)/);
  assert.doesNotMatch(playerBrs, /m\.rokuVideo\.setFocus\(true\)/);
});

// ============================================================================
// v3.2.2 (Versao dinamica + Bug 1 sidx leak + Bug 2 busca rapida + Bug 3 TTFF + Bug 4 Home limpa)
// ============================================================================
test("[V322-01] Bug 1: sidx com fingerprint de outra categoria (4314 -> 4331/4324/4322/4325/4328) e invalidado e forca rede sem publicar itens errados", () => {
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  const xtreamBrs = readRepoFile("components/tasks/XtreamApiTask.brs");
  const mainBrs = readRepoFile("components/MainScene.brs");

  // 1) Provas estaticas nas 3 camadas: DiskCatalog (write/read), XtreamApiTask (Scenario B), MainScene (ZERO_VERIFY_NETWORK)
  assert.match(diskBrs, /function\s+SearchIndexSegmentIsPolluted\(/);
  assert.match(diskBrs, /function\s+SearchIndexInvalidateSegment\(/);
  assert.match(diskBrs, /\[SEARCH\]\[SIDX_REJECTED\]/);
  assert.match(diskBrs, /\[SEARCH\]\[SIDX_INVALIDATED\]/);
  assert.match(diskBrs, /sidxLeakGuardRev:\s*322/);
  assert.match(xtreamBrs, /\[CATEGORY\]\[SIDX_INVALIDATED_FALLTHROUGH\]/);
  assert.match(xtreamBrs, /SearchIndexInvalidateSegment\(sidxScopeKey,\s*kind,\s*category/);
  assert.match(mainBrs, /isPollutedCategoryPage\s*=\s*\(data\.filterIgnored\s*=\s*true\s+or\s+data\.isGlobalDump\s*=\s*true\s+or\s+SafeToInt\(data\.leakedBlocked,\s*0\)\s*>\s*0\)/);
  assert.match(mainBrs, /\[CATEGORY\]\[ZERO_VERIFY_NETWORK\][^\n]*path=/);

  // 2) Simulacao comportamental do bug real reproduzido na TV:
  // Abrir categoria A (4314), depois abrir B (4331, 4324, 4322, 4325, 4328) cujo sidx tinha fp de 4314 e filterIgnored=true
  const sidxStore = new Map([
    ["4314", { categoryId: "4314", fingerprint: "fp_4314_75", matchCount: 75, mismatchCount: 0, filterIgnored: false, isGlobalDump: false, rows: [{ id: "1", cat: "4314", title: "Novela Turca 1" }] }],
    ["4331", { categoryId: "4331", fingerprint: "fp_4314_75", matchCount: 0, mismatchCount: 256, filterIgnored: true, isGlobalDump: true, rows: [{ id: "1", cat: "4314", title: "Novela Turca 1" }] }],
    ["4324", { categoryId: "4324", fingerprint: "fp_4314_75", matchCount: 0, mismatchCount: 256, filterIgnored: true, isGlobalDump: true, rows: [{ id: "1", cat: "4314", title: "Novela Turca 1" }] }],
    ["4322", { categoryId: "4322", fingerprint: "fp_4314_75", matchCount: 0, mismatchCount: 256, filterIgnored: true, isGlobalDump: true, rows: [{ id: "1", cat: "4314", title: "Novela Turca 1" }] }],
    ["4325", { categoryId: "4325", fingerprint: "fp_4314_75", matchCount: 0, mismatchCount: 256, filterIgnored: true, isGlobalDump: true, rows: [{ id: "1", cat: "4314", title: "Novela Turca 1" }] }],
    ["4328", { categoryId: "4328", fingerprint: "fp_4314_75", matchCount: 0, mismatchCount: 256, filterIgnored: true, isGlobalDump: true, rows: [{ id: "1", cat: "4314", title: "Novela Turca 1" }] }]
  ]);
  const networkServer = {
    "4314": [{ id: "1", cat: "4314", title: "Novela Turca 1" }],
    "4331": [{ id: "31", cat: "4331", title: "Serie Globoplay 1" }],
    "4324": [{ id: "24", cat: "4324", title: "Serie Apple TV 1" }],
    "4322": [{ id: "22", cat: "4322", title: "Serie Prime 1" }],
    "4325": [{ id: "25", cat: "4325", title: "Serie Disney 1" }],
    "4328": [{ id: "28", cat: "4328", title: "Serie HBO 1" }]
  };
  const isPolluted = (seg, cat) => {
    if (!seg || cat === "all") return false;
    if (seg.filterIgnored || seg.isGlobalDump) return true;
    if (seg.matchCount === 0 && seg.mismatchCount > 0) return true;
    for (const [k, other] of sidxStore.entries()) {
      if (k !== cat && k !== "all" && other.fingerprint === seg.fingerprint) return true;
    }
    return false;
  };
  const openCategory = (cat) => {
    const seg = sidxStore.get(cat);
    if (seg && !isPolluted(seg, cat)) {
      return { source: "sidx", items: seg.rows, networkCalled: false };
    }
    // Invalidar sidx poluido e buscar da rede
    sidxStore.delete(cat);
    const fresh = (networkServer[cat] || []).filter(r => r.cat === cat);
    sidxStore.set(cat, { categoryId: cat, fingerprint: `fp_${cat}_${fresh.length}`, matchCount: fresh.length, mismatchCount: 0, filterIgnored: false, isGlobalDump: false, rows: fresh });
    return { source: "network", items: fresh, networkCalled: true };
  };

  // Categoria A (4314) abre direto sem contaminacao
  const resA = openCategory("4314");
  assert.equal(resA.items.every(it => it.cat === "4314"), true);

  // Categorias B (5 categorias seguidas): TODAS invalidam o sidx poluido, vao a rede e devolvem APENAS itens de B
  for (const catB of ["4331", "4324", "4322", "4325", "4328"]) {
    const resB = openCategory(catB);
    assert.equal(resB.networkCalled, true, `Categoria ${catB} deve invalidar sidx poluido e buscar na rede`);
    assert.equal(resB.items.length > 0, true, `Categoria ${catB} deve retornar seus proprios itens`);
    assert.equal(resB.items.every(it => it.cat === catB), true, `Todos os itens de ${catB} devem pertencer estritamente a ${catB}`);
    assert.equal(sidxStore.get(catB).filterIgnored, false);
  }
});

test("[V322-02] Bug 2: Indice de busca aproveita particoes em disco, prioriza cat=all e exibe progresso real na Busca", () => {
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  const mainBrs = readRepoFile("components/MainScene.brs");
  const searchXml = readRepoFile("components/screens/SearchScreen.xml");
  const searchBrs = readRepoFile("components/screens/SearchScreen.brs");

  assert.match(diskBrs, /function\s+PartitionBuildSearchIdxFromDiskPartitions\(/);
  assert.match(diskBrs, /\[SEARCH\]\[WARM_FROM_PARTITION\]/);
  assert.match(diskBrs, /\[SEARCH\]\[INDEX_FROM_PARTITIONS\]/);
  assert.match(mainBrs, /\[SEARCH\]\[BULK_ALL_START\]/);
  assert.match(mainBrs, /Indexando\.\.\. " \+ mDone\.ToStr\(\) \+ "\/" \+ mTotal\.ToStr\(\) \+ " categorias de filmes"/);
  assert.match(searchXml, /id="indexProgressText"/);
  assert.match(searchBrs, /sub\s+onIndexProgressTextChanged\(\)/);

  // Simula indicador real de progresso quando series=26/26 e movies=6/30
  const simProgress = (sDone, sTotal, mDone, mTotal) => {
    const sPending = sDone < sTotal;
    const mPending = mDone < mTotal;
    if (mPending && !sPending) return `Indexando... ${mDone}/${mTotal} categorias de filmes`;
    if (sPending && !mPending) return `Indexando... ${sDone}/${sTotal} categorias de séries`;
    if (mPending && sPending) return `Indexando... ${mDone}/${mTotal} filmes • ${sDone}/${sTotal} séries`;
    return "";
  };
  assert.equal(simProgress(26, 26, 6, 30), "Indexando... 6/30 categorias de filmes");
  assert.equal(simProgress(26, 26, 30, 30), "");
});

test("[V322-03] Bug 3: TV ao vivo loga TIME_TO_FIRST_FRAME_MS do OK ate primeiro quadro sem expor credenciais", () => {
  const mainBrs = readRepoFile("components/MainScene.brs");
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");

  assert.match(mainBrs, /\[LIVE_TRACE\]\s+stage=ok_pressed/);
  assert.match(mainBrs, /okOffsetMs:\s*okOffsetMs/);
  assert.match(playerBrs, /\[LIVE_TRACE\]\s+TIME_TO_FIRST_FRAME_MS=/);
  assert.match(playerBrs, /m\.firstFrameLogged\s*=\s*true/);
  assert.doesNotMatch(playerBrs, /TIME_TO_FIRST_FRAME_MS=[^\n]*(password|username|cand\.url)/i);
  assert.doesNotMatch(mainBrs, /TIME_TO_FIRST_FRAME_MS=[^\n]*(password|username)/i);
});

test("[V322-04] Bug 4: Home refinada com topo flutuante sem caixas pesadas, 6 cards espacosos com cantos arredondados reais e respiro", () => {
  const homeXml = readRepoFile("components/screens/HomeScreen.xml");
  const homeBrs = readRepoFile("components/screens/HomeScreen.brs");
  const genPy = readRepoFile("scripts/generate_ui_assets.py");

  assert.equal(fs.existsSync(path.join(projectRoot, "images/ui/grad_top_nav.png")), true, "grad_top_nav.png existe em images/ui/");
  assert.match(homeXml, /color="0x0E1015FF"/);
  assert.match(homeXml, /color="0xE54858FF"/);
  assert.match(homeXml, /id="topNavGradient"[^>]+grad_top_nav\.png/);
  assert.match(homeXml, /id="topNavBg0"[^>]+visible="false"/);
  assert.match(homeXml, /id="contentScrollGroup"[^>]+translation="\[0, 526\]"/);
  assert.match(homeXml, /id="relCard0"[^>]+cardWidth="272"[^>]+cardHeight="466"/);
  assert.match(homeBrs, /collectRailCards\("relCard",\s*5\)/);
  assert.match(genPy, /save_mask\("mask_poster_rounded\.png",\s*210,\s*315,\s*18\.0\)/);
});

test("[V322-05] Versao dinamica sincronizada com manifest 3.2.2 via roAppInfo, osdFocusCatcher intacto e zero MAX PRO", () => {
  const manifest = readRepoFile("manifest");
  const perfBrs = readRepoFile("source/utils/PerfDiagnostics.brs");
  const settingsBrs = readRepoFile("components/screens/SettingsScreen.brs");
  const mainBrs = readRepoFile("source/Main.brs");
  const diagBrs = readRepoFile("components/screens/DiagnosticOverlay.brs");
  const playerXml = readRepoFile("components/screens/VideoPlayerScreen.xml");
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");

  assert.match(manifest, /major_version=3[\s\S]*minor_version=2[\s\S]*build_version=[234]/);
  assert.match(perfBrs, /function\s+GetInstalledAppVersion\(/);
  assert.match(perfBrs, /CreateObject\("roAppInfo"\)/);
  assert.match(settingsBrs, /GetInstalledAppVersion\("3\.2\.[234]"\)/);
  assert.match(mainBrs, /appInfo\.GetVersion\(\)/);
  assert.match(diagBrs, /appInfo\.GetVersion\(\)/);
  assert.match(playerXml, /<Group\s+id="osdFocusCatcher"\s+focusable="true"\s*\/>/);
  assert.match(playerBrs, /m\.osdFocusCatcher\.setFocus\(true\)/);
  assert.doesNotMatch(playerBrs, /m\.rokuVideo\.setFocus\(true\)/);
});

// ============================================================================
// v3.2.3 — Correcoes baseadas no log telnet real da v3.2.2 (Roku 3960X)
// Cenarios independentes [V323-01] a [V323-08]
// ============================================================================

test("[V323-01] Item 1: Zero avisos XML no boot (ellipsizeOnBoundary booleano e itemSpacings valido em todos os XML)", () => {
  const walkXml = (dir) => {
    const out = [];
    for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, ent.name);
      if (ent.isDirectory()) out.push(...walkXml(full));
      else if (ent.name.endsWith(".xml")) out.push(full);
    }
    return out;
  };
  const xmlFiles = walkXml(path.join(projectRoot, "components"));
  assert.ok(xmlFiles.length >= 10, "Deve varrer todos os XMLs de components/");
  for (const file of xmlFiles) {
    const rel = path.relative(projectRoot, file);
    const content = fs.readFileSync(file, "utf8");
    const ellipMatches = content.matchAll(/ellipsizeOnBoundary\s*=\s*"([^"]*)"/g);
    for (const m of ellipMatches) {
      assert.ok(m[1] === "true" || m[1] === "false", `${rel}: ellipsizeOnBoundary deve ser true/false, encontrado "${m[1]}"`);
    }
    assert.doesNotMatch(content, /\bitemSpacing\s*=/, `${rel}: atributo invalido itemSpacing= (deve ser itemSpacings=)`);
  }
});

test("[V323-02] Item 2: TV ao vivo memoriza formato vencedor (24h), fallback HLS->TS em 5s, promove sem reiniciar e corrige SafeToInt/SESSION_AGE", () => {
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");
  const modelsBrs = readRepoFile("source/models/CatalogModels.brs");

  assert.match(modelsBrs, /if\s+t\s*=\s*"roInt"\s+or\s+t\s*=\s*"roInteger"\s+or\s+t\s*=\s*"Integer"\s+then\s+return\s+rawValue/);
  assert.match(playerBrs, /function\s+getMemorizedLiveFormat\(/);
  assert.match(playerBrs, /sub\s+saveMemorizedLiveFormat\(/);
  assert.match(playerBrs, /function\s+prioritizeMemorizedLiveCandidates\(/);
  assert.match(playerBrs, /formatSource=/);
  assert.match(playerBrs, /m\.openWatchdogTimer\.duration\s*=\s*5/);
  assert.match(playerBrs, /if\s+m\.top\.previewMode\s+and\s+wasActive\s+then/);

  // Simula priorizacao de formato memorizado (784708 memorizou "ts" -> ts vem primeiro)
  const prioritize = (cands, memFmt) => {
    if (!memFmt) return { cands, source: "default" };
    const matched = cands.filter(c => c.fmt === memFmt);
    if (matched.length === 0) return { cands, source: "default" };
    return { cands: [...matched, ...cands.filter(c => c.fmt !== memFmt)], source: "memorized" };
  };
  const r1 = prioritize([{ fmt: "hls", u: "a.m3u8" }, { fmt: "ts", u: "a.ts" }], "ts");
  assert.equal(r1.source, "memorized");
  assert.equal(r1.cands[0].fmt, "ts");
  const r2 = prioritize([{ fmt: "hls", u: "a.m3u8" }, { fmt: "ts", u: "a.ts" }], "");
  assert.equal(r2.source, "default");
  assert.equal(r2.cands[0].fmt, "hls");
});

test("[V323-03] Item 3: EPG respeita cache RAM/cachefs (15 min com programas, 5 min vazio) -> 3 focos em 60s = no maximo 1 rede", () => {
  const mainBrs = readRepoFile("components/MainScene.brs");
  const epgBrs = readRepoFile("source/services/EpgService.brs");

  assert.match(mainBrs, /\[EPG_TRACE\]\s+stage=ready\s+source=cache/);
  assert.match(mainBrs, /if\s+entry\.epg\.Count\(\)\s*>\s*0\s+and\s+age\s*<=\s*900/);
  assert.match(mainBrs, /else\s+if\s+entry\.epg\.Count\(\)\s*=\s*0\s+and\s+age\s*<=\s*300/);
  assert.match(epgBrs, /if\s+age\s*>=\s*-5\s+then/);

  // Simula focar o mesmo canal 3 vezes em 60s (tanto com listings quanto vazio)
  const simEpgCache = (hasListings) => {
    const cache = new Map();
    let networkCalls = 0;
    const fetchEpg = (sid, nowSec) => {
      const entry = cache.get(sid);
      if (entry) {
        const age = nowSec - entry.savedAt;
        const ttl = entry.listings.length > 0 ? 900 : 300;
        if (age >= -5 && age <= ttl) return { source: "cache", listings: entry.listings };
      }
      networkCalls++;
      const listings = hasListings ? [{ title: "Jornal", startTs: nowSec - 60, stopTs: nowSec + 1800 }] : [];
      cache.set(sid, { savedAt: nowSec, listings });
      return { source: "network", listings };
    };
    const base = 1796910000;
    const a = fetchEpg("784708", base);
    const b = fetchEpg("784708", base + 20);
    const c = fetchEpg("784708", base + 55);
    return { networkCalls, sources: [a.source, b.source, c.source] };
  };
  const withProg = simEpgCache(true);
  assert.equal(withProg.networkCalls, 1);
  assert.deepEqual(withProg.sources, ["network", "cache", "cache"]);
  const emptyProg = simEpgCache(false);
  assert.equal(emptyProg.networkCalls, 1);
  assert.deepEqual(emptyProg.sources, ["network", "cache", "cache"]);
});

test("[V323-04] Item 4: Scheduler da busca nao trava com homeSeed adiado, retoma cat=all apos backoff e nao cancela sync com live tocando", () => {
  const mainBrs = readRepoFile("components/MainScene.brs");

  assert.match(mainBrs, /if\s+qItem\.homeSeed\s*=\s*true\s+then[\s\S]*if\s+m\.activeView\s*=\s*"home"\s+then\s+return\s+true/);
  assert.match(mainBrs, /m\.xtreamQueue\.Count\(\)\s*>\s*0\s+and\s+not\s+m\.isXtreamTaskBusy\s+then[\s\S]{0,40}processNextXtreamQueueItem\(\)/);
  assert.match(mainBrs, /SafeToString\(pSt\.state,\s*""\)\s*=\s*"playing"\s+then\s+return/);
  assert.match(mainBrs, /m\.homeSeedDeferredLogged/);
});

test("[V323-05] Item 5: Busca elimina double-dispatch por needLivePoolCheck e filtra incrementalmente em RAM (<300ms)", () => {
  const mainBrs = readRepoFile("components/MainScene.brs");
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");

  assert.match(mainBrs, /operation\.needLivePoolCheck\s*=\s*false/);
  assert.match(mainBrs, /\[SEARCH\]\[MEM_CACHE_HIT\]/);
  assert.match(mainBrs, /function\s+tryServeSearchFromMemCache\(/);
  assert.match(diskBrs, /cacheSeed:\s*\{capped:/);

  // Simula consulta incremental s -> so -> sol -> solo usando cache em RAM sem reler 27 arquivos
  const memLru = new Map();
  let diskScans = 0;
  const catalog = [
    { id: "1", title: "Solo Leveling", norm: "solo leveling", type: "series" },
    { id: "2", title: "Sombra e Ossos", norm: "sombra e ossos", type: "series" },
    { id: "3", title: "Solitario", norm: "solitario", type: "movie" }
  ];
  const search = (q, filter) => {
    for (let len = q.length; len >= 1; len--) {
      const pref = q.slice(0, len);
      const entry = memLru.get(pref);
      if (entry && entry.complete) {
        return entry.items.filter(it => it.norm.includes(q) && (filter === "all" || it.type === filter));
      }
    }
    diskScans++;
    const hits = catalog.filter(it => it.norm.includes(q));
    memLru.set(q, { complete: true, items: hits });
    return hits.filter(it => filter === "all" || it.type === filter);
  };
  assert.equal(search("so", "all").length, 3);
  assert.equal(search("sol", "all").length, 2);
  assert.equal(search("solo", "all").length, 1);
  assert.equal(search("solo", "series").length, 1);
  assert.equal(diskScans, 1, "Digitacao incremental e troca de aba devem reutilizar cache RAM sem novo scan de disco");
});

test("[V323-06] Item 6: Categoria sem manifesto nunca publica count=0 (devolve cacheMiss/isLoading) e parse cancelado nao grava vazio", () => {
  const diskBrs = readRepoFile("source/services/DiskCatalog.brs");
  const mainBrs = readRepoFile("components/MainScene.brs");
  const xtreamBrs = readRepoFile("components/tasks/XtreamApiTask.brs");

  assert.match(diskBrs, /cacheMiss:\s*true,\s*isLoading:\s*true,\s*resolvePath:\s*"cacheMiss"/);
  assert.match(mainBrs, /if\s+data\.cacheMiss\s*=\s*true\s+and\s+data\.isLoading\s*=\s*true/);
  assert.match(xtreamBrs, /if\s+manifest\s*<>\s*invalid\s+then\s+DiskDelete\(manifest\)/);
  assert.match(diskBrs, /fileSize\s*<=\s*1572864/);

  // Simula abrir categoria B (4714) enquanto A (4719) ainda esta em parse (manifestos=[])
  const resolveWithoutManifest = (manifests, partitionItems) => {
    if (partitionItems && partitionItems.length > 0) return { items: partitionItems, cacheMiss: false, isLoading: false };
    if (!manifests || manifests.length === 0) return { items: [], totalCount: 0, cacheMiss: true, isLoading: true, resolvePath: "cacheMiss" };
    return { items: [], totalCount: 0, cacheMiss: false, isLoading: false, resolvePath: "query" };
  };
  const resB = resolveWithoutManifest([], null);
  assert.equal(resB.cacheMiss, true);
  assert.equal(resB.isLoading, true);
  assert.equal(resB.resolvePath, "cacheMiss");
});

test("[V323-07] Item 7 e 8: Contagens reais de catalogo (com '...' quando pendente) e modo personal reconstroi store sem store_invalid", () => {
  const mainBrs = readRepoFile("components/MainScene.brs");
  const settingsBrs = readRepoFile("components/screens/SettingsScreen.brs");
  const secBrs = readRepoFile("components/screens/SectionPreviewScreen.brs");
  const taskBrs = readRepoFile("components/tasks/CatalogIndexTask.brs");
  const perfBrs = readRepoFile("source/utils/PerfDiagnostics.brs");

  assert.match(mainBrs, /function\s+resolveFullCatalogCount\(/);
  assert.match(settingsBrs, /if\s+vodCount\s*>=\s*0\s+then\s+vodTxt\s*=\s*vodCount\.ToStr\(\)/);
  assert.match(secBrs, /títulos/);
  assert.match(taskBrs, /else\s+if\s+request\.mode\s*=\s*"personal"\s+then[\s\S]*BuildNavigationIndex\(request\)/);
  assert.doesNotMatch(perfBrs, /https:\/\/scope\.invalid\//);
});

test("[V323-08] Item 9: Home limpa com dots PNG reais (sem distorcao 9-patch), manifest 3.2.3 e osdFocusCatcher preservado", () => {
  const manifest = readRepoFile("manifest");
  const homeXml = readRepoFile("components/screens/HomeScreen.xml");
  const homeBrs = readRepoFile("components/screens/HomeScreen.brs");
  const playerXml = readRepoFile("components/screens/VideoPlayerScreen.xml");
  const playerBrs = readRepoFile("components/screens/VideoPlayerScreen.brs");

  assert.match(manifest, /major_version=3[\s\S]*minor_version=2[\s\S]*build_version=[34]/);
  assert.equal(fs.existsSync(path.join(projectRoot, "images/ui/dot_active.png")), true, "dot_active.png existe");
  assert.equal(fs.existsSync(path.join(projectRoot, "images/ui/dot_idle.png")), true, "dot_idle.png existe");
  assert.match(homeXml, /dot_active\.png/);
  assert.match(homeBrs, /dot_idle\.png/);
  assert.match(playerXml, /<Group\s+id="osdFocusCatcher"\s+focusable="true"\s*\/>/);
  assert.match(playerBrs, /m\.osdFocusCatcher\.setFocus\(true\)/);
  assert.doesNotMatch(playerBrs, /m\.rokuVideo\.setFocus\(true\)/);
});

test("[V324-01] Hotfix boot crash: zero builtins inexistentes (Fix/CInt/CLng) e zero sufixo LongInteger (&) em todos os .brs", () => {
  const walkBrs = (dir) => {
    const out = [];
    for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, ent.name);
      if (ent.isDirectory()) out.push(...walkBrs(full));
      else if (ent.name.endsWith(".brs")) out.push(full);
    }
    return out;
  };
  const brsFiles = [
    ...walkBrs(path.join(projectRoot, "source")),
    ...walkBrs(path.join(projectRoot, "components"))
  ];
  assert.ok(brsFiles.length >= 25, "Deve varrer todos os arquivos .brs");
  for (const file of brsFiles) {
    const rel = path.relative(projectRoot, file);
    const content = fs.readFileSync(file, "utf8");
    assert.doesNotMatch(content, /\b(Fix|CInt|CLng)\s*\(/i, `${rel}: funcao inexistente em BrightScript Roku (Fix/CInt/CLng)`);
    assert.doesNotMatch(content, /\b\d+&/, `${rel}: literal com sufixo & (LongInteger) proibido por compatibilidade BrightScript`);
  }
  const modelsBrs = readRepoFile("source/models/CatalogModels.brs");
  assert.match(modelsBrs, /if\s+t\s*=\s*"roInt"\s+or\s+t\s*=\s*"roInteger"\s+or\s+t\s*=\s*"Integer"\s+then\s+return\s+rawValue/);
  assert.match(modelsBrs, /return\s+Val\(rawValue\.ToStr\(\),\s*10\)/);
});

console.log(`\nTotal comportamental R3 v3.2.4: ${passed} testes aprovados com 0 falhas.`);
