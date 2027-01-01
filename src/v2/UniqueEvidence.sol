// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/// @title UniqueEvidence
/// @notice Una misma evidencia de registro acredita impacto una sola vez por contrato.
/// @dev Cada contrato decide cuándo se reserva: los árboles, que puede registrar cualquiera, al *aprobarlos* un
///      verificador; los lotes y las jornadas, que sólo registran cuentas con rol, al registrarlos o finalizarlos.
///      Los pasos posteriores pueden repetir hash: una guía de pesaje puede cubrir varios lotes.
///      Es un control débil por sí solo: el hash cambia con un solo byte del archivo. No reemplaza al verificador.
abstract contract UniqueEvidence {
    /// @notice Registro (token o campaña) que tiene reservada esa evidencia; 0 = libre.
    mapping(bytes32 evidenceHash => uint256 recordId) public evidenceUsedBy;

    error EvidenceAlreadyUsed(bytes32 evidenceHash, uint256 recordId);

    function _requireUnusedEvidence(bytes32 evidenceHash) internal view {
        uint256 usedBy = evidenceUsedBy[evidenceHash];
        if (usedBy != 0) revert EvidenceAlreadyUsed(evidenceHash, usedBy);
    }

    function _useEvidence(bytes32 evidenceHash, uint256 recordId) internal {
        _requireUnusedEvidence(evidenceHash);
        evidenceUsedBy[evidenceHash] = recordId;
    }
}
