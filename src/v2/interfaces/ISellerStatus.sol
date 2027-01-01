// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/// @notice Lo único que `P2PEscrow` necesita de `OpenSellerRegistry`.
interface ISellerStatus {
    /// @return true si la wallet no está suspendida.
    function isApproved(address account) external view returns (bool);
}
