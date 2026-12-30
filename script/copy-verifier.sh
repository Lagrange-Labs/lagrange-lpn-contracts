#!/usr/bin/env bash
set -e

# redirect stderr to stdout, this prevents foundry from erroring when calling this script directly
exec 2>&1

# get command line arguments
ENV=$1
PP_VERSION=$2
# The curve of the network's Groth16 proofs (the relayer's GROTH16_CURVE): each curve has its own
# public parameters folder, <PP_VERSION>/<CURVE>/, with its own verifier.
CURVE=${3:-${GROTH16_CURVE:-bn254}}

# validate arguments
if [ -z "$ENV" ] || [ -z "$PP_VERSION" ]; then
    echo "Error: ENV and PP_VERSION are required"
    echo "Usage: $0 <ENV> <PP_VERSION> [CURVE]"
    echo "CURVE is bn254 or bls12_381, defaulting to \$GROTH16_CURVE, then to bn254"
    exit 1
fi

# Local overrides must use the same proof encoding as the requested curve.
case "$CURVE" in
    bn254) words=8 ;;
    bls12_381) words=12 ;;
    *)
        echo "Error: Invalid curve '$CURVE'. Must be one of: bn254, bls12_381"
        exit 1
        ;;
esac

# validate environment
if [[ "$ENV" != "dev-0" && "$ENV" != "dev-1" && "$ENV" != "dev-2" && "$ENV" != "dev-3" && "$ENV" != "test" && "$ENV" != "prod" ]]; then
    echo "Error: Invalid environment. Must be one of: dev-X, test, or prod"
    exit 1
fi

VERIFIER_SOL_URL="https://public-parameters.distributed-query.io/$PP_VERSION/$CURVE/groth16_assets/Verifier.sol"
VERIFIER_EXTENSION_URL="https://raw.githubusercontent.com/Lagrange-Labs/mapreduce-plonky2/refs/heads/main/groth16-framework/test_data/Groth16VerifierExtension.sol"
VERIFIER_FOLDER="./script/output/$ENV"
VERIFIER_FILE=$VERIFIER_FOLDER/Verifier.sol.ignore
VERIFIER_EXTENSION_FILE=$VERIFIER_FOLDER/Groth16VerifierExtension.sol.ignore

mkdir -p "$VERIFIER_FOLDER"

# Local sources, used instead of the downloads when set, e.g. to deploy a verifier generated
# by gen-params (its <version>/<curve>/groth16_assets/Verifier.sol) to a devnet:
# - VERIFIER_SOL_PATH: the Verifier.sol to deploy
# - VERIFIER_EXTENSION_PATH: the Groth16VerifierExtension.sol to deploy
if [ -n "${VERIFIER_SOL_PATH:-}" ]; then
    cp "$VERIFIER_SOL_PATH" "$VERIFIER_FILE"
else
    wget -O "$VERIFIER_FILE" "$VERIFIER_SOL_URL"
fi
if [ -n "${VERIFIER_EXTENSION_PATH:-}" ]; then
    cp "$VERIFIER_EXTENSION_PATH" "$VERIFIER_EXTENSION_FILE"
else
    wget -O "$VERIFIER_EXTENSION_FILE" "$VERIFIER_EXTENSION_URL"
fi

# Match the published gnark templates before replacing either source. Older
# fixed-array verifiers cannot be used with the bytes-based extension.
compact_source() {
    sed 's|//.*||' "$1" | tr -d '[:space:]'
}

verifier=$(compact_source "$VERIFIER_FILE")
signature='functionverifyProof(bytescalldataproof,uint256[3]calldatainput)'
if [[ "$verifier" != *"$signature"* ]]; then
    echo "Error: expected verifyProof(bytes,uint256[3]). Regenerate the public parameters."
    exit 1
fi
proof_bytes=$((words * 32))
if [[ "$verifier" != *"${signature}publicview{require(proof.length==$proof_bytes,"* ]]; then
    echo "Error: $CURVE requires a verifyProof length check of $proof_bytes bytes"
    exit 1
fi
if [[ "$verifier" != *"uint32constantGROTH16_PROOF_WORDS=$words;"* ]]; then
    echo "Error: $CURVE requires GROTH16_PROOF_WORDS = $words in Verifier.sol"
    exit 1
fi

extension=$(compact_source "$VERIFIER_EXTENSION_FILE")
if [[ "$extension" != *'this.verifyProof(abi.encodePacked(proofs),inputs);'* ||
      "$extension" != *'uint32constantGROTH16_INPUT_WORDS=3;'* ||
      "$extension" != *'PI_OFFSET=GROTH16_PROOF_WORDS+GROTH16_INPUT_WORDS;'* ]]; then
    echo "Incompatible verifier extension. Supply the matching VERIFIER_EXTENSION_PATH"
    exit 1
fi

cp "$VERIFIER_EXTENSION_FILE" ./src/v2/Groth16VerifierExtension.sol
cp "$VERIFIER_FILE" ./src/v2/Verifier.sol

forge fmt src/v2/Verifier.sol src/v2/Groth16VerifierExtension.sol
