// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {TreeNFTV2} from "../TreeNFTV2.sol";
import {MetadataRenderer} from "./MetadataRenderer.sol";

/// @title TreeMetadata
/// @notice JSON on-chain de `TreeNFTV2`.
contract TreeMetadata is MetadataRenderer {
    using Strings for uint256;

    function tokenURI(address nft, uint256 tokenId) external view returns (string memory) {
        TreeNFTV2 trees = TreeNFTV2(nft);
        TreeNFTV2.Tree memory t = trees.getTree(tokenId);
        string[6] memory keys = ["pending", "verified", "growing", "mature", "dead", "rejected"];
        return _json(
            string.concat("Arbol ToKlean #", tokenId.toString(), " - ", t.species),
            "Arbol plantado y verificado por la comunidad ToKlean. Su crecimiento se registra on-chain.",
            string.concat(trees.imageBaseURI(), "tree-", keys[uint256(t.status)], ".svg"),
            _attributes(t, trees.estimatedCo2Kg(tokenId), trees.checkpointCount(tokenId))
        );
    }

    function statusName(TreeNFTV2.TreeStatus s) public pure returns (string memory) {
        string[6] memory names = ["Pendiente", "Verificado", "Creciendo", "Maduro", "Muerto", "Rechazado"];
        return names[uint256(s)];
    }

    function _attributes(TreeNFTV2.Tree memory t, uint256 co2Kg, uint256 checkpoints)
        private
        pure
        returns (string memory)
    {
        string memory a = string.concat(
            _attr("Especie", t.species),
            ",",
            _attr("Estado", statusName(t.status)),
            ",",
            _attr("Latitud", _formatE6(t.latE6)),
            ",",
            _attr("Longitud", _formatE6(t.lonE6)),
            ","
        );
        return string.concat(
            a,
            _attrNum("Altura (cm)", t.heightCm),
            ",",
            _attrNum("CO2 kg/anio", t.co2KgPerYear),
            ",",
            _attrNum("CO2 estimado (kg)", co2Kg),
            ",",
            _attrNum("Controles", checkpoints),
            ",",
            _attrDate("Plantado", t.plantedAt)
        );
    }
}
