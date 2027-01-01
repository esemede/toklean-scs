// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {MaterialType, MaterialNames} from "../../common/Types.sol";
import {RecyclingBatchNFTV2} from "../RecyclingBatchNFTV2.sol";
import {MetadataRenderer} from "./MetadataRenderer.sol";

/// @title BatchMetadata
/// @notice JSON on-chain de `RecyclingBatchNFTV2`.
contract BatchMetadata is MetadataRenderer {
    using Strings for uint256;
    using MaterialNames for MaterialType;

    function tokenURI(address nft, uint256 tokenId) external view returns (string memory) {
        RecyclingBatchNFTV2 batches = RecyclingBatchNFTV2(nft);
        RecyclingBatchNFTV2.Batch memory b = batches.getBatch(tokenId);
        string memory material = b.material.name();
        return _json(
            string.concat("Lote ToKlean #", tokenId.toString(), " - ", material),
            "Pasaporte de trazabilidad de un lote de material reciclable: cadena de custodia y pesajes on-chain.",
            string.concat(batches.imageBaseURI(), "batch-", uint256(b.material).toString(), ".svg"),
            _attributes(b, material, batches.getSteps(tokenId).length)
        );
    }

    function stageName(RecyclingBatchNFTV2.Stage s) public pure returns (string memory) {
        string[8] memory names = [
            "Recolectado",
            "En centro de acopio",
            "Clasificado",
            "En planta recicladora",
            "Procesado",
            "En fabricante",
            "Consumido",
            "Rechazado"
        ];
        return names[uint256(s)];
    }

    function _attributes(RecyclingBatchNFTV2.Batch memory b, string memory material, uint256 steps)
        private
        pure
        returns (string memory)
    {
        string memory a = string.concat(
            _attr("Material", material),
            ",",
            _attr("Etapa", stageName(b.stage)),
            ",",
            _attr("Peligroso", b.hazardous ? "Si" : "No"),
            ",",
            _attr("Origen", b.origin),
            ","
        );
        return string.concat(
            a,
            _attrNum("Peso declarado (g)", b.declaredGrams),
            ",",
            _attrNum("Peso actual (g)", b.currentGrams),
            ",",
            _attrNum("Consumido (g)", b.consumedGrams),
            ",",
            _attrNum("Pasos", steps),
            ",",
            _attrDate("Recolectado", b.createdAt)
        );
    }
}
