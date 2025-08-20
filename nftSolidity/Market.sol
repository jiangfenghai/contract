// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

// 这是一个用于碎片化 NFT 交易的市场合约
contract FractionalNFTMarket {
    // 订单数据结构，用于存储每个挂单的详细信息
    struct Order {
        address seller; // 卖家的地址
        address nft; // 碎片化 NFT 的合约地址
        uint256 tokenId; // 碎片化 NFT 的唯一 ID
        uint256 totalParts; // NFT 被分解成的总份数
        uint256 soldParts; // 已经卖出的份数
        uint256 unitPrice; // 每份的价格（支付代币）
    }

    IERC20 public paymentToken; // 市场使用的支付代币（例如 USDC、USDT 等）
    uint256 public orderCounter; // 用于为每个新订单生成唯一的 ID
    
    // 映射：订单ID => 订单详情
    mapping(uint256 => Order) public orders;
    
    // 映射：订单ID => 买家地址 => 拥有的份数
    mapping(uint256 => mapping(address => uint256)) public ownership;

    // 订单创建事件，当新的碎片化订单被创建时触发
    event OrderCreated(uint256 indexed orderId, address indexed seller, address indexed nft, uint256 tokenId, uint256 totalParts, uint256 unitPrice);
    
    // 购买碎片事件，当买家购买了 NFT 的一部分时触发
    event FractionBought(uint256 indexed orderId, address indexed buyer, uint256 amount);
    
    // NFT 赎回事件，当有人收集了所有碎片并赎回 NFT 时触发
    event NFTRedeemed(uint256 indexed orderId, address indexed buyer);

    // 构造函数，在部署合约时运行，用于设置支付代币地址
    constructor(address _paymentToken) {
        paymentToken = IERC20(_paymentToken);
    }

    /// @notice 卖家创建碎片化订单。NFT 仍在卖家手中，但市场合约获得其转移权限。
    /// @param nft 要碎片化的 NFT 合约地址
    /// @param tokenId NFT 的唯一 ID
    /// @param totalParts NFT 要分解成的总份数
    /// @param unitPrice 每份的价格
    function createOrder(address nft, uint256 tokenId, uint256 totalParts, uint256 unitPrice) external {
        // 确保分解份数大于0
        require(totalParts > 0, "Invalid part count");
        
        IERC721 erc721 = IERC721(nft);
        // 确保调用者是该 NFT 的所有者
        require(erc721.ownerOf(tokenId) == msg.sender, "Not owner");
        
        // 确保市场合约有权转移该 NFT（需要卖家提前授权）
        require(
            erc721.getApproved(tokenId) == address(this) ||
            erc721.isApprovedForAll(msg.sender, address(this)),
            "Not approved"
        );

        // 创建新的订单结构，并将其存储在 `orders` 映射中
        orders[orderCounter] = Order({
            seller: msg.sender,
            nft: nft,
            tokenId: tokenId,
            totalParts: totalParts,
            soldParts: 0,
            unitPrice: unitPrice
        });

        // 触发订单创建事件
        emit OrderCreated(orderCounter, msg.sender, nft, tokenId, totalParts, unitPrice);
        
        // 订单 ID 计数器递增
        orderCounter++;
    }

    /// @notice 买家购买 NFT 碎片。
    /// @param orderId 要购买的订单 ID
    /// @param partCount 购买的份数
    function buyFraction(uint256 orderId, uint256 partCount) external {
        Order storage order = orders[orderId];
        // 确保购买份数大于0
        require(partCount > 0, "Invalid part count");
        
        // 确保还有足够的份数可供购买
        require(order.soldParts + partCount <= order.totalParts, "Not enough parts");

        // 计算总价
        uint256 cost = order.unitPrice * partCount;
        
        // 从买家钱包转移代币给卖家。这要求买家已提前授权市场合约
        require(paymentToken.transferFrom(msg.sender, order.seller, cost), "Payment failed");

        // 更新订单状态和买家持有的碎片数量
        order.soldParts += partCount;
        ownership[orderId][msg.sender] += partCount;

        // 触发购买碎片事件
        emit FractionBought(orderId, msg.sender, partCount);
    }

    /// @notice 拥有所有碎片的买家可以调用此函数来赎回完整的 NFT。
    /// @param orderId 要赎回的订单 ID
    function redeemNFT(uint256 orderId) external {
        Order storage order = orders[orderId];
        // 确保所有碎片都已售出
        require(order.soldParts == order.totalParts, "Not fully sold");
        
        // 确保调用者拥有所有碎片
        require(ownership[orderId][msg.sender] == order.totalParts, "Not full owner");

        // 从卖家处将 NFT 转移给赎回者
        IERC721(order.nft).safeTransferFrom(order.seller, msg.sender, order.tokenId);
        
        // 删除订单和所有权记录，防止重复赎回
        delete orders[orderId];
        delete ownership[orderId][msg.sender];

        // 触发 NFT 赎回事件
        emit NFTRedeemed(orderId, msg.sender);
    }
}