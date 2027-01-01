// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/// @notice Arma el JSON on-chain de un NFT de impacto V2 leyendo su estado público.
interface IMetadataRenderer {
    function tokenURI(address nft, uint256 tokenId) external view returns (string memory);
}
