// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {ToKleanMarketplace} from "../../src/marketplace/ToKleanMarketplace.sol";
import {ToKleanMerchantRegistry} from "../../src/marketplace/ToKleanMerchantRegistry.sol";
import {ToKleanCatalog} from "../../src/marketplace/ToKleanCatalog.sol";
import {ToKleanCatalogV2} from "../../src/v2/ToKleanCatalogV2.sol";
import {OpenSellerRegistry} from "../../src/v2/OpenSellerRegistry.sol";
import {ProductNFT} from "../../src/marketplace/ProductNFT.sol";
import {MarketplaceBase} from "../MarketplaceBase.t.sol";
import {ProductNFTBase, ProductNFTTest, ProductNFTInvariantTest} from "../ProductNFT.t.sol";
import {ToKleanCatalogTest} from "../ToKleanCatalog.t.sol";
import {ToKleanMarketplaceTest} from "../ToKleanMarketplace.t.sol";
import {MarketplaceFuzzTest} from "../MarketplaceInvariant.t.sol";
import {MarketplaceV2Base} from "./BaseV2.t.sol";
import {ToKleanCatalogV2Test} from "./ToKleanCatalogV2.t.sol";
import {MarketplaceInvariantOnCatalogV2} from "./MarketplaceInvariantV2.t.sol";
import {PassportCustodyInvariantV2} from "./PassportCustodyInvariantV2.t.sol";

/// @dev El registro abierto más las firmas V1, SÓLO para ejecutar las suites existentes sin tocarlas. Postular crea el
///      perfil y aprobar no hace nada. El contrato real no las tiene.
contract OpenRegistryWithV1Signatures is OpenSellerRegistry {
    constructor(address admin) OpenSellerRegistry(admin) {}

    function applyAsMerchant(string calldata profileURI) external {
        _self(abi.encodeCall(this.updateProfile, (profileURI)));
    }

    function reviewMerchant(address, bool) external {}

    function setSuspended(address account, bool suspended) external {
        _self(
            abi.encodeWithSelector(OpenSellerRegistry.setSuspended.selector, account, suspended, "ipfs://r")
        );
    }

    /// @dev delegatecall a sí mismo: conserva `msg.sender`.
    function _self(bytes memory data) private {
        (bool ok, bytes memory ret) = address(this).delegatecall(data);
        if (!ok) {
            assembly ("memory-safe") {
                revert(add(ret, 32), mload(ret))
            }
        }
    }
}

/// @dev `MarketplaceV2Base` con el registro abierto: mismos catálogo V2 y marketplace, sin cambiar su código.
abstract contract OpenRegistryBase is MarketplaceV2Base {
    OpenSellerRegistry open;

    function setUp() public virtual override {
        super.setUp();
        open = new OpenRegistryWithV1Signatures(admin);
        registry = ToKleanMerchantRegistry(address(open));
        (catalogV2, market) = _deployCatalogV2(products, registry, token, Actors(admin, treasury, arbiter));
        catalog = ToKleanCatalog(address(catalogV2));
        bytes32 role = open.MERCHANT_ADMIN_ROLE();
        vm.prank(admin);
        open.grantRole(role, merchantAdmin);
        vm.prank(buyer);
        token.setApprovalForAll(address(market), true);
    }

    function test_RunsOnOpenRegistry() public view {
        assertEq(address(market.registry()), address(open));
        assertEq(address(catalogV2.registry()), address(open));
    }

    /// @dev Las suites V1 prueban "sin aprobar no se puede vender". Ahora sólo lo impide la suspensión: esas pruebas se
    ///      ejecutan con esa cuenta suspendida y deben dar el mismo error.
    function suspendStranger() external {
        _suspend(stranger);
    }

    function _suspend(address who) internal {
        vm.prank(merchantAdmin);
        open.setSuspended(who, true, "ipfs://motivo");
    }

    function _call(bytes4 selector) internal pure returns (bytes[] memory calls) {
        calls = new bytes[](1);
        calls[0] = abi.encodeWithSelector(selector);
    }
}

// ---------------------------------------------------------------- suites existentes sobre el registro abierto

contract CatalogSuiteOnOpenRegistry is OpenRegistryBase, ToKleanCatalogTest {
    function setUp() public override(MarketplaceBase, OpenRegistryBase) {
        super.setUp();
    }

    function beforeTestSetup(bytes4 test) public pure returns (bytes[] memory calls) {
        if (test == ToKleanCatalogTest.test_RevertWhen_ListingWithoutApprovedMerchant.selector) {
            return _call(this.suspendStranger.selector);
        }
    }
}

contract CatalogV2SuiteOnOpenRegistry is OpenRegistryBase, ToKleanCatalogV2Test {
    function setUp() public override(OpenRegistryBase, ToKleanCatalogV2Test) {
        super.setUp();
    }
}

contract MarketplaceSuiteOnOpenRegistry is OpenRegistryBase, ToKleanMarketplaceTest {
    function setUp() public override(MarketplaceBase, OpenRegistryBase) {
        super.setUp();
    }

    /// @dev La prueba de tamaño debe medir el catálogo real, no el que lleva las firmas V1.
    function beforeTestSetup(bytes4 test) public pure returns (bytes[] memory calls) {
        if (test == ToKleanMarketplaceTest.test_DeployedSizeFitsTheGasBudget.selector) {
            return _call(this.useRealContracts.selector);
        }
    }

    function useRealContracts() external {
        registry = ToKleanMerchantRegistry(address(new OpenSellerRegistry(admin)));
        catalog = ToKleanCatalog(address(new ToKleanCatalogV2(products, registry, admin)));
    }
}

contract MarketplaceFuzzOnOpenRegistry is OpenRegistryBase, MarketplaceFuzzTest {
    function setUp() public override(MarketplaceBase, OpenRegistryBase) {
        super.setUp();
    }
}

contract ProductNFTSuiteOnOpenRegistry is OpenRegistryBase, ProductNFTTest {
    function setUp() public override(OpenRegistryBase, ProductNFTBase) {
        super.setUp();
    }

    function beforeTestSetup(bytes4 test) public pure returns (bytes[] memory calls) {
        if (test == ProductNFTTest.test_RevertWhen_CreatingEditionsWithoutPermission.selector) {
            return _call(this.suspendStranger.selector);
        }
    }
}

contract MarketplaceInvariantOnOpenRegistry is OpenRegistryBase, MarketplaceInvariantOnCatalogV2 {
    function setUp() public override(OpenRegistryBase, MarketplaceInvariantOnCatalogV2) {
        super.setUp();
    }
}

contract PassportCustodyInvariantOnOpenRegistry is OpenRegistryBase, PassportCustodyInvariantV2 {
    function setUp() public override(OpenRegistryBase, PassportCustodyInvariantV2) {
        super.setUp();
    }
}

contract ProductNFTInvariantOnOpenRegistry is OpenRegistryBase, ProductNFTInvariantTest {
    function setUp() public override(OpenRegistryBase, ProductNFTInvariantTest) {
        super.setUp();
    }
}

// ---------------------------------------------------------------- comportamiento propio

contract OpenSellerRegistryTest is OpenRegistryBase {
    event MerchantSuspended(address indexed merchant, bool suspended, address indexed by, string reasonURI);
    event MerchantApplied(address indexed merchant, string profileURI);

    address nobody = makeAddr("nobody"); // nunca interactuó con ToKlean

    function _listAs(address who, uint256 paymentId) internal returns (uint256) {
        vm.prank(who);
        return
            catalogV2.createListing(
                ToKleanCatalogV2.Kind.Product, paymentId, 10 ether, 5, META, false, 0, false
            );
    }

    /// @dev Usa el contrato real, sin las firmas añadidas para las suites.
    function _real() internal returns (OpenSellerRegistry r) {
        r = new OpenSellerRegistry(admin);
    }

    function test_AnyWalletCanSellWithoutApprovalOrProfile() public {
        uint256 id = _listAs(nobody, TKN);
        assertTrue(catalogV2.isAvailable(id));
        vm.prank(buyer);
        uint256 orderId = market.buy(id, 1, 10 ether);
        // entrega en mano: el comprador confirma sin que se marque el envío
        vm.prank(buyer);
        market.confirmReceived(orderId);
        vm.prank(buyer);
        market.rate(orderId, 5);
        market.withdraw(nobody, TKN);
        assertEq(token.balanceOf(nobody, TKN), 9.8 ether);

        OpenSellerRegistry.Merchant memory m = open.getMerchant(nobody);
        assertEq(uint8(m.status), uint8(OpenSellerRegistry.Status.Approved));
        assertEq(m.completedSales, 1);
        assertEq(m.since, block.timestamp);
        assertEq(m.profileHash, 0);
        (uint256 avg, uint256 count) = open.ratingOf(nobody);
        assertEq(avg, 500);
        assertEq(count, 1);
    }

    function test_SellerWithoutHistory() public {
        OpenSellerRegistry r = _real();
        assertTrue(r.isApproved(nobody));
        OpenSellerRegistry.Merchant memory m = r.getMerchant(nobody);
        assertEq(uint8(m.status), 2, "Approved vale 2, como en la V1");
        assertEq(m.since, 0);
        (uint256 avg, uint256 count) = r.ratingOf(nobody);
        assertEq(avg + count, 0);
    }

    function test_ProfileIsOptionalAndEditable() public {
        OpenSellerRegistry r = _real();
        uint256 first = 1_750_000_000; // `BaseTest.setUp`
        vm.expectEmit(address(r));
        emit MerchantApplied(nobody, "ipfs://a");
        vm.prank(nobody);
        r.updateProfile("ipfs://a");
        skip(1 days);
        vm.prank(nobody);
        r.updateProfile("ipfs://b");
        OpenSellerRegistry.Merchant memory m = r.getMerchant(nobody);
        assertEq(m.profileHash, keccak256("ipfs://b"));
        assertEq(m.since, first, "la antiguedad no se reinicia");

        vm.startPrank(nobody);
        vm.expectRevert(OpenSellerRegistry.InvalidUri.selector);
        r.updateProfile("");
        string memory max = string(new bytes(256));
        r.updateProfile(max);
        vm.expectRevert(OpenSellerRegistry.InvalidUri.selector);
        r.updateProfile(string.concat(max, "x"));
    }

    function test_SuspendAndReinstateWithReason() public {
        OpenSellerRegistry r = _real();
        vm.expectEmit(address(r));
        emit MerchantSuspended(nobody, true, admin, "ipfs://motivo");
        vm.prank(admin);
        r.setSuspended(nobody, true, "ipfs://motivo");
        assertFalse(r.isApproved(nobody));
        assertEq(uint8(r.getMerchant(nobody).status), 4, "Suspended vale 4, como en la V1");
        vm.prank(nobody);
        vm.expectRevert(abi.encodeWithSelector(OpenSellerRegistry.AccountSuspended.selector, nobody));
        r.updateProfile("ipfs://a");

        vm.startPrank(admin);
        vm.expectRevert(abi.encodeWithSelector(OpenSellerRegistry.AccountSuspended.selector, nobody));
        r.setSuspended(nobody, true, "ipfs://otra");
        r.setSuspended(nobody, false, "ipfs://apelacion");
        assertTrue(r.isApproved(nobody));
        vm.expectRevert(abi.encodeWithSelector(OpenSellerRegistry.NotSuspended.selector, nobody));
        r.setSuspended(nobody, false, "ipfs://x");
    }

    function test_RevertWhen_SuspendingWithoutReasonOrRole() public {
        OpenSellerRegistry r = _real();
        vm.startPrank(admin);
        vm.expectRevert(OpenSellerRegistry.InvalidUri.selector);
        r.setSuspended(nobody, true, "");
        vm.expectRevert(OpenSellerRegistry.InvalidUri.selector);
        r.setSuspended(nobody, true, string(new bytes(257)));
        vm.stopPrank();

        bytes32 role = r.MERCHANT_ADMIN_ROLE();
        vm.prank(stranger);
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, stranger, role)
        );
        r.setSuspended(nobody, true, "ipfs://r");
    }

    function test_SuspendedModeratorCannotReinstateItself() public {
        vm.prank(admin);
        open.setSuspended(merchantAdmin, true, "ipfs://r");
        vm.prank(merchantAdmin);
        vm.expectRevert(OpenSellerRegistry.SelfReview.selector);
        open.setSuspended(merchantAdmin, false, "ipfs://r");
    }

    function test_SuspensionBlocksSellingButNotOpenOrders() public {
        uint256 id = _listAs(nobody, TKN);
        vm.prank(buyer);
        uint256 orderId = market.buy(id, 1, 10 ether);
        vm.prank(nobody);
        market.markShipped(orderId, "toklean:entrega/1");
        _suspend(nobody);

        vm.prank(buyer);
        vm.expectRevert(abi.encodeWithSelector(ToKleanCatalogV2.ListingNotAvailable.selector, id));
        market.buy(id, 1, 10 ether);
        vm.prank(nobody);
        vm.expectRevert(abi.encodeWithSelector(ToKleanCatalogV2.NotMerchant.selector, nobody));
        catalogV2.createListing(ToKleanCatalogV2.Kind.Product, TKN, 1 ether, 1, META, false, 0, false);

        vm.prank(buyer);
        market.confirmReceived(orderId);
        market.withdraw(nobody, TKN);
        assertEq(token.balanceOf(nobody, TKN), 9.8 ether);
    }

    function test_SuspensionKeepsSalesRatingsAndProfile() public {
        vm.prank(nobody);
        open.updateProfile("ipfs://a");
        uint256 id = _listAs(nobody, TKN);
        vm.prank(buyer);
        uint256 orderId = market.buy(id, 1, 10 ether);
        vm.prank(buyer);
        market.confirmReceived(orderId);
        OpenSellerRegistry.Merchant memory before = open.getMerchant(nobody);
        _suspend(nobody);
        vm.prank(merchantAdmin);
        open.setSuspended(nobody, false, "ipfs://r");
        assertEq(keccak256(abi.encode(open.getMerchant(nobody))), keccak256(abi.encode(before)));
    }

    function test_RevertWhen_OnlyTheMarketplaceRecords() public {
        OpenSellerRegistry r = _real();
        bytes32 role = r.MARKETPLACE_ROLE();
        bytes memory err =
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, admin, role);
        vm.startPrank(admin);
        vm.expectRevert(err);
        r.recordSale(admin);
        vm.expectRevert(err);
        r.recordRating(admin, 5);
        r.grantRole(role, admin);
        vm.expectRevert(abi.encodeWithSelector(OpenSellerRegistry.InvalidScore.selector, 0));
        r.recordRating(nobody, 0);
        vm.expectRevert(abi.encodeWithSelector(OpenSellerRegistry.InvalidScore.selector, 6));
        r.recordRating(nobody, 6);
    }

    function test_RevertWhen_ZeroAdmin() public {
        vm.expectRevert(OpenSellerRegistry.ZeroAddress.selector);
        new OpenSellerRegistry(address(0));
    }

    function test_DeployedSizeFitsTheGasBudget() public {
        assertLt(address(_real()).code.length, 4_000);
    }
}
