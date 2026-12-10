#!/usr/bin/env bash
set -e

# redirect stderr to stdout, this prevents foundry from erroring when calling this script directly
exec 2>&1

# get command line arguments
ENV=$1
PP_VERSION=$2

# validate arguments
if [ -z "$ENV" ] || [ -z "$PP_VERSION" ]; then
    echo "Error: ENV and PP_VERSION are required"
    echo "Usage: $0 <ENV> <PP_VERSION>"
    exit 1
fi

# validate environment
if [[ "$ENV" != "dev-0" && "$ENV" != "dev-1" && "$ENV" != "dev-2" && "$ENV" != "dev-3" && "$ENV" != "test" && "$ENV" != "prod" ]]; then
    echo "Error: Invalid environment. Must be one of: dev-X, test, or prod"
    exit 1
fi

VERIFIER_SOL_URL="https://public-parameters.distributed-query.io/$PP_VERSION/groth16_assets/Verifier.sol"
VERIFIER_EXTENSION_URL="https://raw.githubusercontent.com/Lagrange-Labs/mapreduce-plonky2/refs/heads/main/groth16-framework/test_data/Groth16VerifierExtension.sol"
VERIFIER_FOLDER="./script/output/$ENV"
VERIFIER_FILE=$VERIFIER_FOLDER/Verifier.sol.ignore
VERIFIER_EXTENSION_FILE=$VERIFIER_FOLDER/Groth16VerifierExtension.sol.ignore

mkdir -p $VERIFIER_FOLDER

# Local sources, used instead of the downloads when set, e.g. to deploy a verifier generated
# by gen-params (its groth16_assets*/Verifier.sol, such as a BLS12-381 one) to a devnet:
# - VERIFIER_SOL_PATH: the Verifier.sol to deploy
# - VERIFIER_EXTENSION_PATH: the Groth16VerifierExtension.sol to deploy
if [ -n "${VERIFIER_SOL_PATH:-}" ]; then
    cp "$VERIFIER_SOL_PATH" $VERIFIER_FILE
else
    wget -O $VERIFIER_FILE $VERIFIER_SOL_URL
fi
if [ -n "${VERIFIER_EXTENSION_PATH:-}" ]; then
    cp "$VERIFIER_EXTENSION_PATH" $VERIFIER_EXTENSION_FILE
else
    wget -O $VERIFIER_EXTENSION_FILE $VERIFIER_EXTENSION_URL
fi

# Groth16VerifierExtension reads the proof size from the verifier's GROTH16_PROOF_WORDS (8 for
# BN254, 16 for BLS12-381). Verifiers generated before it was introduced are all BN254 ones:
# give them the BN254 value, before the contract's closing brace.
if ! grep -q 'GROTH16_PROOF_WORDS' $VERIFIER_FILE; then
    if [ "$(tail -n 1 $VERIFIER_FILE)" != "}" ]; then
        echo "Verifier.sol has no GROTH16_PROOF_WORDS and does not end with the contract's closing brace"
        exit 1
    fi
    echo "Verifier.sol has no GROTH16_PROOF_WORDS: adding the BN254 value (8)"
    { sed '$d' $VERIFIER_FILE; printf '\n    uint32 constant GROTH16_PROOF_WORDS = 8;\n}\n'; } > $VERIFIER_FILE.tmp
    mv $VERIFIER_FILE.tmp $VERIFIER_FILE
fi

cp $VERIFIER_EXTENSION_FILE ./src/v2/Groth16VerifierExtension.sol
cp $VERIFIER_FILE ./src/v2/Verifier.sol

forge fmt
