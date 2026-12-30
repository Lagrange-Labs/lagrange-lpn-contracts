// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Test} from "forge-std/Test.sol";
import {Verifier} from "../../src/v2/Verifier.sol";
import {
    Groth16VerifierExtension
} from "../../src/v2/Groth16VerifierExtension.sol";

contract ProofLayoutHarness is Groth16VerifierExtension {
    function check(bytes32[] calldata data)
        external
        view
        returns (uint256[3] memory, bytes32)
    {
        return (verifyGroth16Proof(data), data[PI_OFFSET]);
    }

    function layout() external pure returns (uint32, bytes32) {
        return (GROTH16_PROOF_WORDS, CIRCUIT_DIGEST);
    }
}

contract Groth16VerifierExtensionTest is Test {
    ProofLayoutHarness internal extension = new ProofLayoutHarness();

    // Run against both the checked-in BN254 pair and generated release pairs.
    // Mock only the verifier call so the real extension must parse the packet.
    function testVerifierCalldataAndPublicInputOffset() public {
        (uint32 n, bytes32 digest) = extension.layout();
        assertTrue(n == 8 || n == 12);
        bytes32[] memory data = new bytes32[](n + 4);
        bytes memory proof;
        for (uint256 i; i < n; ++i) {
            data[i] = keccak256(abi.encode(i));
            proof = bytes.concat(proof, data[i]);
        }
        data[n] = digest;
        data[n + 1] = bytes32(uint256(2));
        data[n + 2] = bytes32(uint256(3));
        data[n + 3] = keccak256("block");
        uint256[3] memory inputs = [uint256(digest), 2, 3];

        bytes memory expected =
            abi.encodeCall(Verifier.verifyProof, (proof, inputs));
        vm.expectCall(address(extension), expected);
        vm.mockCall(address(extension), expected, bytes(""));
        (uint256[3] memory parsed, bytes32 blockHash) = extension.check(data);
        assertEq(blockHash, keccak256("block"));
        assertEq(abi.encode(parsed), abi.encode(inputs));
    }

    function testWrongCircuitDigestReverts() public {
        (uint32 n, bytes32 digest) = extension.layout();
        bytes32[] memory data = new bytes32[](n + 4);
        data[n] = ~digest;
        vm.expectRevert(
            "The first Groth16 input must be equal to the circuit digest"
        );
        extension.check(data);
    }
}
