// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {BaseTest} from "../Base.t.sol";
import {MarketplaceBase} from "../MarketplaceBase.t.sol";
import {TreeNFTTest} from "../TreeNFT.t.sol";
import {RecyclingBatchNFTTest} from "../RecyclingBatchNFT.t.sol";
import {CircularProductNFTTest} from "../CircularProductNFT.t.sol";
import {CleanupActionNFTTest} from "../CleanupActionNFT.t.sol";
import {ToKleanCatalogTest} from "../ToKleanCatalog.t.sol";
import {ToKleanMarketplaceTest} from "../ToKleanMarketplace.t.sol";
import {MarketplaceFuzzTest} from "../MarketplaceInvariant.t.sol";
import {ProductNFTBase, ProductNFTTest} from "../ProductNFT.t.sol";
import {LivingProductTest} from "../LivingProduct.t.sol";
import {TreeNFT} from "../../src/TreeNFT.sol";
import {RecyclingBatchNFT} from "../../src/RecyclingBatchNFT.sol";
import {CircularProductNFT} from "../../src/CircularProductNFT.sol";
import {CleanupActionNFT} from "../../src/CleanupActionNFT.sol";
import {IRecyclingBatch} from "../../src/interfaces/IRecyclingBatch.sol";
import {ToKleanCatalog} from "../../src/marketplace/ToKleanCatalog.sol";
import {ToKleanCatalogV2} from "../../src/v2/ToKleanCatalogV2.sol";
import {CleanupActionNFTV2} from "../../src/v2/CleanupActionNFTV2.sol";
import {CleanupMetadata} from "../../src/v2/metadata/CleanupMetadata.sol";
import {ImpactV2Base, MarketplaceV2Base, DeployCatalogV2} from "./BaseV2.t.sol";

// Las pruebas de la V1, sin copiarlas ni modificarlas, ejecutadas contra los contratos V2. También comprueban que la
// interfaz que usan (funciones, eventos y errores) sigue siendo la misma: se llaman con los tipos de la V1.

contract TreeSuiteOnV2 is ImpactV2Base, TreeNFTTest {
    function setUp() public override {
        super.setUp();
        _deployImpactV2();
        trees = TreeNFT(address(treesV2));
    }
}

/// @dev Sustituye `batches` por la V2 y vuelve a desplegar `CircularProductNFT`, que la fija como inmutable.
abstract contract BatchesV2Base is ImpactV2Base {
    function setUp() public virtual override {
        super.setUp();
        _deployImpactV2();
        batches = RecyclingBatchNFT(address(batchesV2));
        products = new CircularProductNFT(
            admin,
            "ipfs://img/",
            IRecyclingBatch(address(batches)),
            IERC721(address(ideas)),
            energyFactors,
            CircularProductNFT.CleanCriteria({
                minRecycledContentBps: 3000, minRenewableEnergyBps: 5000, maxCo2eGramsPerKg: 2000
            })
        );
        vm.startPrank(admin);
        batches.grantRole(batches.CONSUMER_ROLE(), address(products));
        products.grantRole(products.MANUFACTURER_ROLE(), manufacturer);
        products.grantRole(products.VERIFIER_ROLE(), verifier);
        vm.stopPrank();
    }
}

contract BatchSuiteOnV2 is BatchesV2Base, RecyclingBatchNFTTest {
    function setUp() public override(BaseTest, BatchesV2Base) {
        super.setUp();
    }
}

/// @dev El pasaporte actual, sin cambios, consumiendo lotes V2.
contract CircularProductSuiteOnBatchesV2 is BatchesV2Base, CircularProductNFTTest {
    function setUp() public override(BaseTest, BatchesV2Base) {
        super.setUp();
    }
}

/// @dev `setUp` de las dos suites siguientes no es `virtual`: el cambio a V2 se hace con `beforeTestSetup`, el gancho de
///      Foundry previo a cada prueba. `test_RunsOnV2` comprueba que el gancho se ejecutó.
abstract contract SwapBeforeTest {
    function beforeTestSetup(bytes4) public pure returns (bytes[] memory calls) {
        calls = new bytes[](1);
        calls[0] = abi.encodeWithSignature("useV2()");
    }
}

contract CleanupSuiteOnV2 is CleanupActionNFTTest, SwapBeforeTest {
    CleanupActionNFTV2 v2;

    function useV2() external {
        v2 = new CleanupActionNFTV2(admin, "ipfs://img/", new CleanupMetadata());
        cleanups = CleanupActionNFT(address(v2));
        vm.startPrank(admin);
        cleanups.grantRole(cleanups.ORGANIZER_ROLE(), organizer);
        cleanups.grantRole(cleanups.VERIFIER_ROLE(), verifier);
        vm.stopPrank();
        vm.prank(organizer);
        uint256 id = cleanups.createCampaign(
            "Limpieza rio Tinguiririca",
            "San Fernando",
            -34_585_000,
            -70_989_000,
            uint64(block.timestamp),
            uint64(block.timestamp + 1 days)
        );
        assertEq(id, cid, "las hojas Merkle de la suite usan este id");
    }

    function test_RunsOnV2() public view {
        assertEq(address(cleanups), address(v2));
        assertTrue(address(v2.renderer()) != address(0));
    }
}

contract LivingProductSuiteOnCatalogV2 is LivingProductTest, DeployCatalogV2, SwapBeforeTest {
    ToKleanCatalogV2 catalogV2;

    function useV2() external {
        (catalogV2, market) = _deployCatalogV2(products, registry, token, Actors(admin, treasury, arbiter));
        catalog = ToKleanCatalog(address(catalogV2));
        vm.prank(buyer);
        token.setApprovalForAll(address(market), true);
        vm.prank(admin);
        catalog.setLiving(address(living));
    }

    function test_RunsOnV2() public view {
        assertEq(address(catalog), address(catalogV2));
        assertEq(address(market.catalog()), address(catalogV2));
    }
}

contract CatalogSuiteOnV2 is MarketplaceV2Base, ToKleanCatalogTest {
    function setUp() public override(MarketplaceBase, MarketplaceV2Base) {
        super.setUp();
    }
}

contract MarketplaceSuiteOnCatalogV2 is MarketplaceV2Base, ToKleanMarketplaceTest {
    function setUp() public override(MarketplaceBase, MarketplaceV2Base) {
        super.setUp();
    }

    /// @dev La prueba de tamaño debe medir el catálogo real, no el que lleva las firmas V1 para estas suites.
    function beforeTestSetup(bytes4 test) public pure returns (bytes[] memory calls) {
        if (test != ToKleanMarketplaceTest.test_DeployedSizeFitsTheGasBudget.selector) return calls;
        calls = new bytes[](1);
        calls[0] = abi.encodeWithSelector(MarketplaceSuiteOnCatalogV2.useRealCatalog.selector);
    }

    function useRealCatalog() external {
        catalog = ToKleanCatalog(address(new ToKleanCatalogV2(products, registry, admin)));
    }
}

contract MarketplaceFuzzOnCatalogV2 is MarketplaceV2Base, MarketplaceFuzzTest {
    function setUp() public override(MarketplaceBase, MarketplaceV2Base) {
        super.setUp();
    }
}

contract ProductNFTSuiteOnCatalogV2 is MarketplaceV2Base, ProductNFTTest {
    function setUp() public override(MarketplaceV2Base, ProductNFTBase) {
        super.setUp();
    }
}
