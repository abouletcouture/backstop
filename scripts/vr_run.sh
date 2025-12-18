#!/usr/bin/env bash
set -u

# -------- Config --------
BUCKET="powergo-motor-media"
REGION="ca-central-1"
PREFIX="public/temp/backstop"

S3_REF="s3://${BUCKET}/${PREFIX}/reference"
RUN_ID="$(date +"%Y-%m-%d_%H%M%S")"
S3_RUN="s3://${BUCKET}/${PREFIX}/runs/${RUN_ID}"

LOCAL_REF="backstop_data/bitmaps_reference"
LOCAL_TEST="backstop_data/bitmaps_test"
LOCAL_REPORT="backstop_data/html_report"

# -------- Flags --------
UPDATE_REFERENCE=false
# CLI parsing
REFERENCE_URL=""
SITES_MAP=""
PAIRS=""
for arg in "$@"; do
  case "$arg" in
    --update-reference)
      UPDATE_REFERENCE=true
      ;;
    --reference-url=*|--referenceUrl=*)
      REFERENCE_URL="${arg#*=}"
      ;;
    --sites=*)
      SITES_MAP="${arg#*=}"
      ;;
    --pairs=*)
      PAIRS="${arg#*=}"
      ;;
    *)
      ;;
  esac
done

BACKSTOP_CONFIG="backstop.dynamic.json"
TMP_REPORT_ROOT="backstop_data/html_report_sites"

echo "=== Visual Regression Run: ${RUN_ID} ==="
echo "S3 baseline: ${S3_REF}"
echo "S3 run:      ${S3_RUN}"
if [ -n "${REFERENCE_URL}" ]; then
  echo "Reference URL: ${REFERENCE_URL}"
fi
if [ -n "${SITES_MAP}" ]; then
  echo "Sites: ${SITES_MAP}"
fi
if [ -n "${PAIRS}" ]; then
  echo "Pairs: ${PAIRS}"
fi
echo

## -------- Multi-site orchestration --------
MULTI=false
if [[ -n "${PAIRS}" && "${PAIRS}" == *,* ]]; then
  MULTI=true
elif [[ -n "${SITES_MAP}" && "${SITES_MAP}" == *,* ]]; then
  MULTI=true
fi

OVERALL_EXIT=0

if [ "${MULTI}" = true ]; then
  echo "0) Multi-site mode enabled"
  rm -rf "${TMP_REPORT_ROOT}"
  mkdir -p "${TMP_REPORT_ROOT}"

  if [ "$UPDATE_REFERENCE" = false ]; then
    echo "1) Using existing baseline from S3"
    echo "2) Pull baselines from S3 -> ${LOCAL_REF}"
    rm -rf "${LOCAL_REF}"
    mkdir -p "${LOCAL_REF}"
    aws s3 sync "${S3_REF}/" "${LOCAL_REF}/"
  else
    echo "1) --update-reference enabled (per-site)"
  fi

  IFS=',' read -r -a ITEMS <<< "${PAIRS:-${SITES_MAP}}"
  for ITEM in "${ITEMS[@]}"; do
    SITE_KEY="${ITEM%%=*}"
    echo
    echo "── Site: ${SITE_KEY} ─────────────────────────────────────────────"

    if [ -n "${PAIRS}" ]; then
      # ITEM is "siteKey=referenceUrl"
      SINGLE_PAIRS="${ITEM}"
      echo "Build config for pair: ${SINGLE_PAIRS}"
      VR_PAIRS="${SINGLE_PAIRS}" VR_REFERENCE_URL="" VR_SITES="" node scripts/build_backstop_config.js
    else
      # ITEM is either "siteKey" or "name=host" (legacy)
      echo "Build config for site: ${ITEM} (reference: ${REFERENCE_URL})"
      VR_PAIRS="" VR_REFERENCE_URL="${REFERENCE_URL}" VR_SITES="${ITEM}" node scripts/build_backstop_config.js
    fi

    if [ "$UPDATE_REFERENCE" = true ]; then
      echo "Capture reference for ${SITE_KEY}"
      npx backstop reference --configPath="${BACKSTOP_CONFIG}"
    fi

    echo "Run test for ${SITE_KEY}"
    set +e
    npx backstop test --configPath="${BACKSTOP_CONFIG}"
    TEST_EXIT=$?
    set -e
    if [ $TEST_EXIT -ne 0 ]; then
      OVERALL_EXIT=$TEST_EXIT
    fi

    # Stash per-site report into grouped folder
    if [ -d "${LOCAL_REPORT}" ]; then
      mkdir -p "${TMP_REPORT_ROOT}/${SITE_KEY}"
      rsync -a "${LOCAL_REPORT}/" "${TMP_REPORT_ROOT}/${SITE_KEY}/"
    fi
  done

  # Replace report root with grouped reports
  rm -rf "${LOCAL_REPORT}"
  mv "${TMP_REPORT_ROOT}" "${LOCAL_REPORT}"
else
  # -------- Single run (original behavior) --------
  echo "0) Build Backstop config (${BACKSTOP_CONFIG})"
  VR_REFERENCE_URL="${REFERENCE_URL}" VR_SITES="${SITES_MAP}" VR_PAIRS="${PAIRS}" node scripts/build_backstop_config.js
  echo

  # -------- Optional: update baseline from referenceUrl --------
  if [ "$UPDATE_REFERENCE" = true ]; then
    echo "⚠️  --update-reference enabled"
    echo "1) Regenerating baseline locally from referenceUrl (backstop reference)..."
    npx backstop reference --configPath="${BACKSTOP_CONFIG}"

    echo
    echo "2) Uploading updated baseline to S3 (reference/)..."
    aws s3 sync "${LOCAL_REF}/" "${S3_REF}/" --delete
    echo
  else
    echo "1) Using existing baseline from S3"
  fi

  # -------- Pull baseline (always, to ensure local matches S3) --------
  echo "3) Pull baselines from S3 -> ${LOCAL_REF}"
  rm -rf "${LOCAL_REF}"
  mkdir -p "${LOCAL_REF}"
  aws s3 sync "${S3_REF}/" "${LOCAL_REF}/"

  # -------- Run test --------
  echo
  echo "4) Run backstop test"
  set +e
  npx backstop test --configPath="${BACKSTOP_CONFIG}"
  OVERALL_EXIT=$?
  set -e
fi

# -------- Upload artifacts (always) --------
echo
echo "5) Upload report + screenshots to S3"

# HTML report
if [ -d "${LOCAL_REPORT}" ]; then
  aws s3 sync "${LOCAL_REPORT}/" "${S3_RUN}/html_report/"
else
  echo "WARN: ${LOCAL_REPORT} not found"
fi

# Test screenshots
if [ -d "${LOCAL_TEST}" ]; then
  aws s3 sync "${LOCAL_TEST}/" "${S3_RUN}/bitmaps_test/"
else
  echo "WARN: ${LOCAL_TEST} not found"
fi

# Reference screenshots (needed so report can display baselines)
if [ -d "${LOCAL_REF}" ]; then
  aws s3 sync "${LOCAL_REF}/" "${S3_RUN}/bitmaps_reference/"
else
  echo "WARN: ${LOCAL_REF} not found"
fi

# -------- Output links --------
echo
echo "6) Links"
REPORT_PATH="${PREFIX}/runs/${RUN_ID}/html_report/index.html"
REPORT_HTTP="https://${BUCKET}.s3.${REGION}.amazonaws.com/${REPORT_PATH}"

echo "Report (HTTP): ${REPORT_HTTP}"
echo "Report (S3):   s3://${BUCKET}/${REPORT_PATH}"

echo
if [ "${MULTI}" = true ]; then
  # List per-site report links:
  if [[ -n "${PAIRS}" ]]; then
    IFS=',' read -r -a ITEMS <<< "${PAIRS}"
  else
    IFS=',' read -r -a ITEMS <<< "${SITES_MAP}"
  fi
  for ITEM in "${ITEMS[@]}"; do
    SITE_KEY="${ITEM%%=*}"
    SITE_REPORT_PATH="${PREFIX}/runs/${RUN_ID}/html_report/${SITE_KEY}/index.html"
    SITE_REPORT_HTTP="https://${BUCKET}.s3.${REGION}.amazonaws.com/${SITE_REPORT_PATH}"
    echo " - ${SITE_KEY}: ${SITE_REPORT_HTTP}"
  done
fi

if [ $OVERALL_EXIT -ne 0 ]; then
  echo "Result: ❌ FAILED (diffs found). Exit code: ${OVERALL_EXIT}"
else
  echo "Result: ✅ PASSED."
fi

exit $OVERALL_EXIT
