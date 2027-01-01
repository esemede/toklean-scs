// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {IMetadataRenderer} from "./IMetadataRenderer.sol";

/// @title MetadataRenderer
/// @notice Piezas comunes para armar el JSON on-chain de los NFTs de impacto V2.
/// @dev Sin estado ni permisos: cualquiera puede llamarlo y sólo lee funciones públicas del NFT. El formato es el de
///      `ImpactNFTBase` V1, byte a byte (lo comprueba `test/v2/ImpactV2.t.sol`).
abstract contract MetadataRenderer is IMetadataRenderer {
    using Strings for uint256;

    function _json(
        string memory name,
        string memory description,
        string memory image,
        string memory attributes
    ) internal pure returns (string memory) {
        string memory json = string.concat(
            '{"name":"',
            Strings.escapeJSON(name),
            '","description":"',
            Strings.escapeJSON(description),
            '","image":"',
            Strings.escapeJSON(image),
            '","attributes":[',
            attributes,
            "]}"
        );
        return string.concat("data:application/json;base64,", Base64.encode(bytes(json)));
    }

    function _attr(string memory trait, string memory value) internal pure returns (string memory) {
        return string.concat('{"trait_type":"', trait, '","value":"', Strings.escapeJSON(value), '"}');
    }

    function _attrNum(string memory trait, uint256 value) internal pure returns (string memory) {
        return string.concat('{"trait_type":"', trait, '","value":', value.toString(), "}");
    }

    function _attrDate(string memory trait, uint256 timestamp) internal pure returns (string memory) {
        return string.concat(
            '{"display_type":"date","trait_type":"', trait, '","value":', timestamp.toString(), "}"
        );
    }

    /// @dev Formatea un entero escalado 1e6 (p.ej. coordenadas) como decimal: -33456789 -> "-33.456789".
    function _formatE6(int256 value) internal pure returns (string memory) {
        uint256 abs = value < 0 ? uint256(-value) : uint256(value);
        string memory frac = (abs % 1e6).toString();
        while (bytes(frac).length < 6) {
            frac = string.concat("0", frac);
        }
        return string.concat(value < 0 ? "-" : "", (abs / 1e6).toString(), ".", frac);
    }
}
