// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// ERC20接口
interface IERC20 {
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}

// ERC721接口
interface IERC721 {
    function transferFrom(address from, address to, uint256 tokenId) external;
    function ownerOf(uint256 tokenId) external view returns (address);
    function getApproved(uint256 tokenId) external view returns (address);
}

// NFT交易市场主合约
contract Marketplace {
    struct Order {
        uint256 tokenId;
        address nftContract;
        address seller;
        uint256 price;
        bool active;
    }

    IERC20 public paymentToken;
    uint256 public orderIdCounter;
    mapping(uint256 => Order) public orders;

    constructor(address _paymentToken) {
        paymentToken = IERC20(_paymentToken);
    }

    // 创建挂单
    function createOrder(address nftContract, uint256 tokenId, uint256 price) external {
        require(IERC721(nftContract).ownerOf(tokenId) == msg.sender, "Not owner");
        require(IERC721(nftContract).getApproved(tokenId) == address(this), "Not approved");

        orderIdCounter++;
        orders[orderIdCounter] = Order({
            tokenId: tokenId,
            nftContract: nftContract,
            seller: msg.sender,
            price: price,
            active: true
        });
    }

    // 购买NFT
    function buy(uint256 orderId) external {
        Order storage o = orders[orderId];
        require(o.active, "Order inactive");

        // 先转ERC20支付币到卖家
        require(paymentToken.transferFrom(msg.sender, o.seller, o.price), "ERC20 transfer failed");

        // 再转NFT到买家
        IERC721(o.nftContract).transferFrom(o.seller, msg.sender, o.tokenId);

        // 挂单失效
        o.active = false;
    }
}
