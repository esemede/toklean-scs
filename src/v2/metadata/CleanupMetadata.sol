// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {CleanupActionNFTV2} from "../CleanupActionNFTV2.sol";
import {MetadataRenderer} from "./MetadataRenderer.sol";

/// @title CleanupMetadata
/// @notice JSON on-chain de `CleanupActionNFTV2`.
contract CleanupMetadata is MetadataRenderer {
    using Strings for uint256;

    function tokenURI(address nft, uint256 tokenId) external view returns (string memory) {
        CleanupActionNFTV2 cleanups = CleanupActionNFTV2(nft);
        (uint256 campaignId, uint96 grams) = cleanups.badges(tokenId);
        CleanupActionNFTV2.Campaign memory c = cleanups.getCampaign(campaignId);
        return _json(
            string.concat("Limpieza ToKlean #", tokenId.toString(), " - ", c.name),
            "Insignia intransferible por participar en una accion de limpieza verificada por ToKlean.",
            string.concat(cleanups.imageBaseURI(), "cleanup.svg"),
            _attributes(c, grams)
        );
    }

    function _attributes(CleanupActionNFTV2.Campaign memory c, uint96 grams)
        private
        pure
        returns (string memory)
    {
        return string.concat(
            _attr("Campania", c.name),
            ",",
            _attr("Lugar", c.location),
            ",",
            _attrNum("Gramos recolectados", grams),
            ",",
            _attrNum("Participantes", c.claims),
            ",",
            _attrDate("Fecha", c.startsAt)
        );
    }
}
