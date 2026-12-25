// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {CircularProductNFT} from "../CircularProductNFT.sol";
import {RecyclingBatchNFT} from "../RecyclingBatchNFT.sol";
import {RecyclingIdeaNFT} from "../RecyclingIdeaNFT.sol";
import {MaterialType} from "../common/Types.sol";
import {ToKleanCatalog} from "./ToKleanCatalog.sol";
import {ToKleanMarketplace} from "./ToKleanMarketplace.sol";
import {ToKleanMerchantRegistry} from "./ToKleanMerchantRegistry.sol";

/// @title ProductImpact
/// @notice Impacto ambiental de los productos vendidos con `ProductNFT`: qué material reciclado trazado lleva cada
///         pasaporte, cuánto CO2e **se estima** que evitó y cuánto de eso se acreditó a cada comprador. También valida
///         contra el marketplace las ediciones y pedidos que le consulta `ProductNFT`.
/// @dev - Es una estimación informativa, no una compensación (offset) ni un crédito de carbono. El registro por cuenta
///        no es transferible, aunque el NFT sí lo sea.
///      - Cada pasaporte se vincula a una sola edición en toda su vida y el reparto redondea a la baja: lo acreditado
///        nunca supera el total del pasaporte.
///      - La mezcla de materiales sólo existe en los eventos del pasaporte, así que la declara el fabricante y se
///        contrasta con lo que sí se puede leer: suma exacta de `recycledGrams`, lotes de ese fabricante y, por lote,
///        nunca más gramos que los consumidos en total. Puede confundir lotes entre productos suyos, no inventar masa.
contract ProductImpact is AccessControl {
    uint256 private constant BPS = 10_000;
    /// @notice Tope de sensatez de la tabla: 10 kg de CO2e evitado por kg reciclado.
    uint256 public constant MAX_CO2E_FACTOR = 10_000;

    struct Impact {
        uint128 recycledGrams;
        uint128 co2eAvoidedGrams; // estimado
    }

    /// @notice Único contrato que vincula pasaportes y acredita impacto.
    address public immutable nft;
    ToKleanMarketplace public immutable marketplace;
    ToKleanCatalog public immutable catalog;
    ToKleanMerchantRegistry public immutable registry;
    CircularProductNFT public immutable passports;
    RecyclingBatchNFT public immutable batches;
    RecyclingIdeaNFT public immutable ideas;

    /// @notice g de CO2e evitado estimado por kg reciclado, por `MaterialType`.
    uint16[16] public co2eFactors;
    mapping(uint256 passportId => uint256) public editionOfPassport;
    /// @notice Impacto total del pasaporte, fijado con los factores vigentes al declarar los materiales.
    mapping(uint256 passportId => Impact) public passportImpact;
    /// @notice Tienda autorizada por el fabricante a vender el pasaporte (el fabricante no necesita autorización).
    mapping(uint256 passportId => address) public authorizedMerchant;
    /// @notice Gramos de cada lote ya atribuidos a algún pasaporte.
    mapping(uint256 batchId => uint256) public attributedGrams;
    /// @notice Impacto acumulado por cuenta (intransferible).
    mapping(address account => Impact) public impactOf;

    event MaterialsDeclared(
        uint256 indexed passportId,
        address indexed manufacturer,
        uint256 recycledGrams,
        uint256 co2eAvoidedGrams,
        CircularProductNFT.MaterialInput[] inputs
    );
    event MerchantAuthorized(uint256 indexed passportId, address indexed merchant);
    event PassportLinked(uint256 indexed passportId, uint256 indexed editionId, address indexed merchant);
    /// @notice Ciclo cerrado: lotes trazados -> producto certificado -> venta completada -> recepción con el QR.
    event ImpactCredited(
        uint256 indexed editionId,
        address indexed claimer,
        uint256 indexed passportId,
        uint256 unitIndex,
        uint256 recycledGrams,
        uint256 co2eAvoidedGrams
    );
    /// @dev El pasaporte dejó de estar certificado: se entrega el NFT pero no se acredita impacto.
    event ImpactSkipped(
        uint256 indexed editionId, address indexed claimer, uint256 indexed passportId, uint256 unitIndex
    );
    event Co2eFactorUpdated(MaterialType indexed material, uint16 gramsPerKg);

    error ZeroAddress();
    error OnlyNft();
    error NotOrderBuyer(uint256 orderId);
    error OrderNotForEdition(uint256 orderId);
    error OrderNotCompleted(uint256 orderId);
    error NotMerchant(address account);
    error NotSeller(uint256 listingId);
    error SupplyMustBeOne();
    error PassportNotInListing(uint256 passportId);
    error IdeaRejected(uint256 ideaId);
    error IdeaMismatch(uint256 passportId, uint256 ideaId);
    error PassportNotCertified(uint256 passportId);
    error PassportNotAuthorized(uint256 passportId, address merchant);
    error PassportNotInCustody(uint256 passportId);
    error PassportAlreadyLinked(uint256 passportId, uint256 editionId);
    error MaterialsNotDeclared(uint256 passportId);
    error MaterialsAlreadyDeclared(uint256 passportId);
    error MaterialsMismatch(uint256 declaredGrams, uint256 recycledGrams);
    error NotManufacturer(uint256 passportId);
    error NotBatchOfManufacturer(uint256 batchId);
    error BatchOverAttributed(uint256 batchId);
    error FactorTooHigh(uint256 value);

    modifier onlyNft() {
        if (msg.sender != nft) revert OnlyNft();
        _;
    }

    /// @param nft_ Dirección (calculada de antemano) de `ProductNFT`, que se despliega justo después y revierte si no
    ///        coincide. Así no hace falta un paso de cableado con privilegios.
    constructor(ToKleanMarketplace marketplace_, address nft_, address admin) {
        if (nft_ == address(0) || admin == address(0)) revert ZeroAddress();
        nft = nft_;
        // El resto se lee del marketplace para que no se pueda cablear una combinación incoherente.
        marketplace = marketplace_;
        catalog = marketplace_.catalog();
        registry = marketplace_.registry();
        passports = catalog.products();
        batches = RecyclingBatchNFT(address(passports.batches()));
        ideas = RecyclingIdeaNFT(address(passports.ideas()));
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        // Orden de `MaterialType`. Valores deliberadamente bajos y PENDIENTES de validación técnica: no salen de una
        // fuente verificada (ver docs/NFT-PRODUCTO.md). 0 donde el ahorro es dudoso o depende del proceso.
        uint16[16] memory f =
            [uint16(900), 700, 600, 700, 600, 500, 6000, 1200, 200, 400, 300, 500, 0, 500, 0, 0];
        for (uint256 i; i < f.length; ++i) {
            _setFactor(MaterialType(i), f[i]);
        }
    }

    // ================================================================== fabricante

    /// @notice El fabricante declara, una sola vez, de qué lotes salió el material del pasaporte (los mismos del evento
    ///         `MaterialUsed`). Fija el CO2e evitado estimado con los factores vigentes.
    function declareMaterials(uint256 passportId, CircularProductNFT.MaterialInput[] calldata inputs)
        external
    {
        CircularProductNFT.Product memory p = passports.getProduct(passportId);
        if (p.manufacturer != msg.sender) revert NotManufacturer(passportId);
        if (passportImpact[passportId].recycledGrams != 0) revert MaterialsAlreadyDeclared(passportId);
        uint256 grams;
        uint256 co2e;
        for (uint256 i; i < inputs.length; ++i) {
            uint256 batchId = inputs[i].batchId;
            uint256 g = inputs[i].grams;
            // Un lote consumido ya no cambia de dueño: sigue siendo del fabricante que lo consumió.
            if (batches.ownerOf(batchId) != msg.sender) revert NotBatchOfManufacturer(batchId);
            RecyclingBatchNFT.Batch memory b = batches.getBatch(batchId);
            if ((attributedGrams[batchId] += g) > b.consumedGrams) revert BatchOverAttributed(batchId);
            grams += g;
            co2e += g * co2eFactors[uint256(b.material)] / 1000;
        }
        if (grams == 0 || grams != p.recycledGrams) revert MaterialsMismatch(grams, p.recycledGrams);
        // grams <= 2^96 y factor <= 10^4: caben en 128 bits
        passportImpact[passportId] = Impact(uint128(grams), uint128(co2e));
        emit MaterialsDeclared(passportId, msg.sender, grams, co2e, inputs);
    }

    /// @notice El fabricante autoriza a una tienda a vincular el pasaporte (address(0) revoca).
    function authorizeMerchant(uint256 passportId, address merchant) external {
        if (passports.manufacturerOf(passportId) != msg.sender) revert NotManufacturer(passportId);
        authorizedMerchant[passportId] = merchant;
        emit MerchantAuthorized(passportId, merchant);
    }

    // ================================================================== ProductNFT

    /// @notice Valida una edición nueva (tienda aprobada, publicación propia, idea y pasaporte) y deja el pasaporte
    ///         vinculado para siempre. Devuelve la idea de la edición (con pasaporte, la que lo inspiró).
    function link(uint256 listingId, address merchant, uint256 supply, uint256 passportId, uint256 ideaId)
        external
        onlyNft
        returns (uint256)
    {
        if (!registry.isApproved(merchant)) revert NotMerchant(merchant);
        ToKleanCatalog.Listing memory l = catalog.getListing(listingId);
        if (l.seller != merchant) revert NotSeller(listingId);
        // Un producto con pasaporte en custodia se vende una vez: más unidades nunca podrían reclamarse.
        if (l.hasProduct && supply != 1) revert SupplyMustBeOne();
        if (passportId == 0) {
            if (ideaId != 0) {
                // Omitir el pasaporte que la publicación sí tiene no puede servir para atribuirle una idea ajena.
                if (l.hasProduct) revert IdeaMismatch(l.productTokenId, ideaId);
                if (ideas.getIdea(ideaId).status == RecyclingIdeaNFT.IdeaStatus.Rejected) {
                    revert IdeaRejected(ideaId);
                }
            }
            return ideaId;
        }
        if (l.hasProduct && l.productTokenId != passportId) revert PassportNotInListing(passportId);
        CircularProductNFT.Product memory p = passports.getProduct(passportId);
        if (p.status != CircularProductNFT.CleanStatus.Certified) revert PassportNotCertified(passportId);
        if (merchant != p.manufacturer && merchant != authorizedMerchant[passportId]) {
            revert PassportNotAuthorized(passportId, merchant);
        }
        if (editionOfPassport[passportId] != 0) {
            revert PassportAlreadyLinked(passportId, editionOfPassport[passportId]);
        }
        if (passportImpact[passportId].recycledGrams == 0) revert MaterialsNotDeclared(passportId);
        // Un pasaporte ya vendido (en LivingProduct o de un comprador) describe el producto de otra persona.
        // Que lo tenga el catálogo no basta: puede ser por otra publicación. `nftEscrowed` sólo es cierto mientras lo
        // custodia por ésta (se apaga al cerrarla o venderla) y arriba ya se exigió que el pasaporte sea el suyo.
        address holder = passports.ownerOf(passportId);
        if (l.hasProduct ? !l.nftEscrowed : holder != merchant && holder != p.manufacturer) {
            revert PassportNotInCustody(passportId);
        }
        if (ideaId != 0 && ideaId != p.inspiredByIdea) revert IdeaMismatch(passportId, ideaId);
        editionOfPassport[passportId] = listingId;
        emit PassportLinked(passportId, listingId, merchant);
        return p.inspiredByIdea;
    }

    /// @notice Valida que `buyer` compró la edición y que el pedido está `Completed` (ni abierto, ni reembolsado, ni
    ///         resuelto por disputa). Devuelve lo que necesita `ProductNFT` para limitar unidades y calcular la recompensa.
    /// @return qty Unidades del pedido.
    /// @return fee Comisión realmente pagada: `feeBps` quedó fijado al comprar y el cálculo es el del marketplace.
    /// @return paymentId Id del token con que se pagó.
    function checkOrder(uint256 orderId, uint256 editionId, address buyer)
        external
        view
        returns (uint256 qty, uint256 fee, uint256 paymentId)
    {
        ToKleanMarketplace.Order memory o = marketplace.getOrder(orderId);
        if (o.buyer != buyer) revert NotOrderBuyer(orderId);
        if (o.listingId != editionId) revert OrderNotForEdition(orderId);
        if (o.status != ToKleanMarketplace.OrderStatus.Completed) revert OrderNotCompleted(orderId);
        return (o.qty, o.amount * o.feeBps / BPS, o.paymentId);
    }

    /// @notice Acredita a `account` la parte de una unidad (1/`supply`, a la baja). `ProductNFT` garantiza que cada
    ///         unidad se reclama una sola vez y que `supply` no cambia.
    function credit(address account, uint256 editionId, uint256 unitIndex, uint256 passportId, uint256 supply)
        external
        onlyNft
    {
        if (passports.statusOf(passportId) != CircularProductNFT.CleanStatus.Certified) {
            emit ImpactSkipped(editionId, account, passportId, unitIndex);
            return;
        }
        Impact memory total = passportImpact[passportId];
        uint128 grams = uint128(total.recycledGrams / supply);
        uint128 co2e = uint128(total.co2eAvoidedGrams / supply);
        Impact storage mine = impactOf[account];
        mine.recycledGrams += grams;
        mine.co2eAvoidedGrams += co2e;
        emit ImpactCredited(editionId, account, passportId, unitIndex, grams, co2e);
    }

    // ================================================================== administración

    /// @notice Factor de CO2e evitado estimado (g por kg). No cambia los pasaportes ya declarados.
    function setCo2eFactor(MaterialType material, uint16 gramsPerKg) external onlyRole(DEFAULT_ADMIN_ROLE) {
        _setFactor(material, gramsPerKg);
    }

    function _setFactor(MaterialType material, uint16 gramsPerKg) private {
        if (gramsPerKg > MAX_CO2E_FACTOR) revert FactorTooHigh(gramsPerKg);
        co2eFactors[uint256(material)] = gramsPerKg;
        emit Co2eFactorUpdated(material, gramsPerKg);
    }
}
