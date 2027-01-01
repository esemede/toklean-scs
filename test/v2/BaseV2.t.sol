// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {CommonBase} from "forge-std/Base.sol";
import {BaseTest} from "../Base.t.sol";
import {MarketplaceBase} from "../MarketplaceBase.t.sol";
import {ToKleanToken} from "../../src/token/ToKleanToken.sol";
import {ToKleanCatalog} from "../../src/marketplace/ToKleanCatalog.sol";
import {ToKleanMarketplace} from "../../src/marketplace/ToKleanMarketplace.sol";
import {LivingProduct} from "../../src/marketplace/LivingProduct.sol";
import {ToKleanMerchantRegistry} from "../../src/marketplace/ToKleanMerchantRegistry.sol";
import {CircularProductNFT} from "../../src/CircularProductNFT.sol";
import {TreeNFTV2} from "../../src/v2/TreeNFTV2.sol";
import {RecyclingBatchNFTV2} from "../../src/v2/RecyclingBatchNFTV2.sol";
import {CleanupActionNFTV2} from "../../src/v2/CleanupActionNFTV2.sol";
import {ToKleanCatalogV2} from "../../src/v2/ToKleanCatalogV2.sol";
import {TreeMetadata} from "../../src/v2/metadata/TreeMetadata.sol";
import {BatchMetadata} from "../../src/v2/metadata/BatchMetadata.sol";
import {CleanupMetadata} from "../../src/v2/metadata/CleanupMetadata.sol";

/// @dev Firmas V1 de `createListing` y `updateListing`, SÓLO para ejecutar las pruebas de la V1 sin tocarlas: toman como
///      esperados el destino y el stock vigentes. Se ejecuta con delegatecall desde `CatalogWithV1Signatures`, así que
///      `address(this)` es el catálogo y `msg.sender`, el vendedor.
contract V1Signatures {
    function createListing(
        ToKleanCatalogV2.Kind kind,
        uint256 paymentId,
        uint128 price,
        uint32 stock,
        string calldata metadataURI,
        bool hasProduct,
        uint256 passportId
    ) external returns (uint256) {
        address living = ToKleanCatalogV2(address(this)).living();
        bool toLiving = hasProduct && living != address(0)
            && LivingProduct(living).getUnit(passportId).producer != address(0);
        bytes memory ret = _catalog(
            abi.encodeCall(
                ToKleanCatalogV2.createListing,
                (kind, paymentId, price, stock, metadataURI, hasProduct, passportId, toLiving)
            )
        );
        return abi.decode(ret, (uint256));
    }

    function updateListing(uint256 listingId, uint128 price, uint32 stock, string calldata metadataURI)
        external
    {
        uint32 current = ToKleanCatalogV2(address(this)).getListing(listingId).stock;
        _catalog(
            abi.encodeCall(ToKleanCatalogV2.updateListing, (listingId, price, current, stock, metadataURI))
        );
    }

    function _catalog(bytes memory data) private returns (bytes memory ret) {
        bool ok;
        (ok, ret) = address(this).delegatecall(data);
        if (!ok) {
            assembly ("memory-safe") {
                revert(add(ret, 32), mload(ret))
            }
        }
    }
}

/// @dev El catálogo V2 más un `fallback` a `V1Signatures`. El contrato real no lo tiene.
contract CatalogWithV1Signatures is ToKleanCatalogV2 {
    address private immutable v1Signatures = address(new V1Signatures());

    constructor(CircularProductNFT p, ToKleanMerchantRegistry r, address admin)
        ToKleanCatalogV2(p, r, admin)
    {}

    fallback() external {
        address target = v1Signatures;
        assembly {
            calldatacopy(0, 0, calldatasize())
            let ok := delegatecall(gas(), target, 0, calldatasize(), 0, 0)
            returndatacopy(0, 0, returndatasize())
            if iszero(ok) { revert(0, returndatasize()) }
            return(0, returndatasize())
        }
    }
}

/// @dev Despliega los NFTs de impacto V2 con los mismos roles que `BaseTest`.
abstract contract ImpactV2Base is BaseTest {
    TreeNFTV2 treesV2;
    RecyclingBatchNFTV2 batchesV2;
    CleanupActionNFTV2 cleanupsV2;

    function _deployImpactV2() internal {
        treesV2 = new TreeNFTV2(admin, "ipfs://img/", new TreeMetadata());
        batchesV2 = new RecyclingBatchNFTV2(admin, "ipfs://img/", new BatchMetadata());
        cleanupsV2 = new CleanupActionNFTV2(admin, "ipfs://img/", new CleanupMetadata());
        vm.startPrank(admin);
        treesV2.grantRole(treesV2.VERIFIER_ROLE(), verifier);
        batchesV2.grantRole(batchesV2.VERIFIER_ROLE(), verifier);
        batchesV2.grantRole(batchesV2.COLLECTOR_ROLE(), collector);
        batchesV2.grantRole(batchesV2.COLLECTION_CENTER_ROLE(), center);
        batchesV2.grantRole(batchesV2.RECYCLER_ROLE(), recycler);
        batchesV2.grantRole(batchesV2.MANUFACTURER_ROLE(), manufacturer);
        cleanupsV2.grantRole(cleanupsV2.ORGANIZER_ROLE(), organizer);
        cleanupsV2.grantRole(cleanupsV2.VERIFIER_ROLE(), verifier);
        vm.stopPrank();
    }
}

/// @dev Despliega el catálogo V2 y `ToKleanMarketplace` (sin cambios de código) apuntando a él, con sus roles.
abstract contract DeployCatalogV2 is CommonBase {
    struct Actors {
        address admin;
        address treasury;
        address arbiter;
    }

    function _deployCatalogV2(
        CircularProductNFT products,
        ToKleanMerchantRegistry registry,
        ToKleanToken token,
        Actors memory a
    ) internal returns (ToKleanCatalogV2 catalogV2, ToKleanMarketplace market) {
        catalogV2 = new CatalogWithV1Signatures(products, registry, a.admin);
        market = new ToKleanMarketplace(
            token, ToKleanCatalog(address(catalogV2)), registry, a.admin, a.treasury, 200, 1000
        );
        vm.startPrank(a.admin);
        token.grantRole(token.MINTER_ROLE(), address(market));
        catalogV2.setMarketplace(address(market));
        registry.grantRole(registry.MARKETPLACE_ROLE(), address(market));
        market.grantRole(market.ARBITER_ROLE(), a.arbiter);
        vm.stopPrank();
    }
}

abstract contract MarketplaceV2Base is MarketplaceBase, DeployCatalogV2 {
    ToKleanCatalogV2 catalogV2;

    function setUp() public virtual override {
        super.setUp();
        (catalogV2, market) = _deployCatalogV2(products, registry, token, Actors(admin, treasury, arbiter));
        catalog = ToKleanCatalog(address(catalogV2));
        vm.prank(buyer);
        token.setApprovalForAll(address(market), true);
    }
}
