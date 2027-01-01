// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {IMetadataRenderer} from "./metadata/IMetadataRenderer.sol";

/// @title ImpactNFTBaseV2
/// @notice Base común para los NFTs de impacto ambiental de ToKlean.
/// @dev - Roles con AccessControl (el admin debería ser un Safe multisig o el Timelock de gobernanza).
///      - Pausa de emergencia que bloquea mint, transferencias y registro de evidencias.
///      - Metadata 100% on-chain (JSON en base64); sólo la imagen apunta a `imageBaseURI`. Respecto de la V1, el
///        JSON lo arma `renderer`, un contrato aparte, sin estado ni permisos: con ese código dentro, el NFT no cabe
///        en el tope de 16.777.216 de gas por transacción de Sepolia (EIP-7825). La salida es la misma.
///      - Las evidencias se guardan como hash (keccak256/sha256 del archivo) + URI (IPFS/Arweave).
abstract contract ImpactNFTBaseV2 is ERC721, AccessControl, Pausable {
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");
    /// @notice Validadores/auditores independientes (ONGs, municipios, certificadoras).
    bytes32 public constant VERIFIER_ROLE = keccak256("VERIFIER_ROLE");

    /// @notice Arma `tokenURI`. Inmutable: nadie puede cambiar cómo se muestra un NFT ya emitido.
    IMetadataRenderer public immutable renderer;

    uint256 private _nextTokenId = 1;
    string public imageBaseURI;

    event ImageBaseURIUpdated(string uri);

    error ZeroAddress();
    error EmptyEvidence();
    error EmptyString();
    error InvalidCoordinates();
    error NotTokenOwner(uint256 tokenId, address caller);
    error SelfVerification(uint256 tokenId, address verifier);

    constructor(
        string memory name_,
        string memory symbol_,
        address admin,
        string memory imageBaseURI_,
        IMetadataRenderer renderer_
    ) ERC721(name_, symbol_) {
        if (admin == address(0) || address(renderer_).code.length == 0) {
            revert ZeroAddress();
        }
        renderer = renderer_;
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(PAUSER_ROLE, admin);
        imageBaseURI = imageBaseURI_;
    }

    // ------------------------------------------------------------------ admin

    function pause() external onlyRole(PAUSER_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(PAUSER_ROLE) {
        _unpause();
    }

    function setImageBaseURI(string calldata uri) external onlyRole(DEFAULT_ADMIN_ROLE) {
        imageBaseURI = uri;
        emit ImageBaseURIUpdated(uri);
    }

    // ------------------------------------------------------------------ views

    function totalMinted() public view returns (uint256) {
        return _nextTokenId - 1;
    }

    function exists(uint256 tokenId) public view returns (bool) {
        return _ownerOf(tokenId) != address(0);
    }

    function tokenURI(uint256 tokenId) public view virtual override returns (string memory) {
        _requireOwned(tokenId);
        return renderer.tokenURI(address(this), tokenId);
    }

    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(ERC721, AccessControl)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }

    // --------------------------------------------------------------- hooks

    /// @dev Pausa global de movimientos de tokens (mint, transfer, burn).
    function _update(address to, uint256 tokenId, address auth)
        internal
        virtual
        override
        whenNotPaused
        returns (address)
    {
        return super._update(to, tokenId, auth);
    }

    // ------------------------------------------------------------- helpers

    /// @dev Usa `_mint` (no `_safeMint`) para evitar callbacks de reentrada durante el registro.
    function _mintNext(address to) internal returns (uint256 tokenId) {
        tokenId = _nextTokenId++;
        _mint(to, tokenId);
    }

    function _requireTokenOwner(uint256 tokenId) internal view {
        if (ownerOf(tokenId) != msg.sender) revert NotTokenOwner(tokenId, msg.sender);
    }

    function _requireEvidence(bytes32 evidenceHash) internal pure {
        if (evidenceHash == bytes32(0)) revert EmptyEvidence();
    }

    function _requireNonEmpty(string calldata value) internal pure {
        if (bytes(value).length == 0) revert EmptyString();
    }

    function _checkCoordinates(int32 latE6, int32 lonE6) internal pure {
        if (latE6 < -90e6 || latE6 > 90e6 || lonE6 < -180e6 || lonE6 > 180e6) revert InvalidCoordinates();
    }
}
