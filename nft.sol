// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC721/extensions/ERC721URIStorage.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

// 定义NFT智能合约
contract YourCollectible is ERC721URIStorage, Ownable {
    uint256 private _tokenIds; // 记录当前NFT的ID
    mapping(uint256 => uint256) public tokenPrices; // 存储每个NFT的价格

    // 构造函数，显式调用ERC721URIStorage和Ownable的构造函数
    constructor() ERC721("Your Collectible", "YC") Ownable(msg.sender) {}
     
    // 铸造新NFT并分配给指定地址
    function mintItem(address to, string memory uri) public virtual returns (uint256) {
        _tokenIds++;
        uint256 newItemId = _tokenIds;
        _safeMint(to, newItemId);
        _setTokenURI(newItemId, uri);
        return newItemId;
    }

    // 设置NFT的价格，只有所有者可以操作
    function setTokenPrice(uint256 tokenId, uint256 price) public {
        require(ownerOf(tokenId) == msg.sender, "Only the owner can set the price");
        tokenPrices[tokenId] = price;
    }

    // 购买NFT，只有当支付的金额等于设定价格时交易成功
    function buyNFT(uint256 tokenId) public payable virtual {
        uint256 price = tokenPrices[tokenId];
        require(price > 0, "This item is not for sale");
        require(msg.value == price, "Incorrect payment amount");

        address seller = ownerOf(tokenId);
        _transfer(seller, msg.sender, tokenId);
        payable(seller).transfer(msg.value);
        tokenPrices[tokenId] = 0;
    }
}

// 扩展功能的NFT合约，包括版税、历史记录、拍卖等
contract YourCollectibleWithExtendedFeatures is YourCollectible {
    // 存储版税相关信息
    mapping(uint256 => address) private _creators;
    uint256 public royaltyPercentage = 5; // 版税百分比

    // 铸造NFT并设置版税接收者
    function mintItem(address to, string memory uri) public override returns (uint256) {
        uint256 tokenId = super.mintItem(to, uri);
        _creators[tokenId] = msg.sender;
        return tokenId;
    }

    // 购买NFT时支付版税
    function buyNFT(uint256 tokenId) public payable override {
        uint256 price = tokenPrices[tokenId];
        require(price > 0, "This item is not for sale");
        require(msg.value == price, "Incorrect payment amount");

        address seller = ownerOf(tokenId);
        address creator = _creators[tokenId];
        uint256 royaltyAmount = (msg.value * royaltyPercentage) / 100;
        uint256 sellerAmount = msg.value - royaltyAmount;

        _transfer(seller, msg.sender, tokenId);
        payable(creator).transfer(royaltyAmount);
        payable(seller).transfer(sellerAmount);
        tokenPrices[tokenId] = 0;
    }

    // 设置版税百分比，只有合约所有者可以操作
    function setRoyaltyPercentage(uint256 percentage) public onlyOwner {
        royaltyPercentage = percentage;
    }

    // 交易历史记录
    struct TransactionHistory {
        address seller;
        address buyer;
        uint256 price;
        uint256 timestamp;
    }

    mapping(uint256 => TransactionHistory[]) public tokenTransactionHistory;

    // 购买NFT并记录交易历史
    function buyNFTWithHistory(uint256 tokenId) public payable {
        uint256 price = tokenPrices[tokenId];
        require(price > 0, "This item is not for sale");
        require(msg.value == price, "Incorrect payment amount");

        address seller = ownerOf(tokenId);
        _transfer(seller, msg.sender, tokenId);

        tokenTransactionHistory[tokenId].push(TransactionHistory({
            seller: seller,
            buyer: msg.sender,
            price: msg.value,
            timestamp: block.timestamp
        }));

        payable(seller).transfer(msg.value);
        tokenPrices[tokenId] = 0;
    }

    // 获取NFT的交易历史记录
    function getTokenTransactionHistory(uint256 tokenId) public view returns (TransactionHistory[] memory) {
        return tokenTransactionHistory[tokenId];
    }

    // 拍卖功能
    struct Auction {
        address seller;
        uint256 minBid;
        uint256 highestBid;
        address highestBidder;
        uint256 endTime;
        bool isActive;
    }

    mapping(uint256 => Auction) public auctions;

    // 启动NFT拍卖，设置最低出价和持续时间
    function startAuction(uint256 tokenId, uint256 minBid, uint256 auctionDuration) public {
        require(ownerOf(tokenId) == msg.sender, "Only the owner can start an auction");
        require(!auctions[tokenId].isActive, "Auction is already active");

        auctions[tokenId] = Auction({
            seller: msg.sender,
            minBid: minBid,
            highestBid: 0,
            highestBidder: address(0),
            endTime: block.timestamp + auctionDuration,
            isActive: true
        });
    }

    // 竞拍NFT
    function placeBid(uint256 tokenId) public payable {
        Auction storage auction = auctions[tokenId];
        require(auction.isActive, "Auction is not active");
        require(block.timestamp < auction.endTime, "Auction has ended");
        require(msg.value > auction.minBid && msg.value > auction.highestBid, "Bid is too low");

        if (auction.highestBidder != address(0)) {
            payable(auction.highestBidder).transfer(auction.highestBid);
        }

        auction.highestBid = msg.value;
        auction.highestBidder = msg.sender;
    }

    // 结束NFT拍卖
    function endAuction(uint256 tokenId) public {
        Auction storage auction = auctions[tokenId];
        require(auction.isActive, "Auction is not active");
        require(block.timestamp >= auction.endTime, "Auction has not ended");

        auction.isActive = false;
        if (auction.highestBidder != address(0)) {
            _transfer(auction.seller, auction.highestBidder, tokenId);
            payable(auction.seller).transfer(auction.highestBid);
        }
    }

    // 租赁功能
    struct Rental {
        address renter;
        uint256 rentPrice;
        uint256 startTime;
        uint256 duration;
        bool active;
    }

    mapping(uint256 => Rental) public rentals;

    // 创建NFT租赁
    function createRental(uint256 tokenId, uint256 rentPrice, uint256 duration) public {
        require(ownerOf(tokenId) == msg.sender, "Only the owner can create a rental");
        require(!rentals[tokenId].active, "NFT is already rented");

        rentals[tokenId] = Rental({
            renter: address(0),
            rentPrice: rentPrice,
            startTime: 0,
            duration: duration,
            active: true
        });
    }

    // 租借NFT
    function rentNFT(uint256 tokenId) public payable {
        Rental storage rental = rentals[tokenId];
        require(rental.active, "NFT is not available for rent");
        require(msg.value == rental.rentPrice, "Incorrect rent amount");

        rental.renter = msg.sender;
        rental.startTime = block.timestamp;
        _transfer(ownerOf(tokenId), msg.sender, tokenId);
        payable(ownerOf(tokenId)).transfer(msg.value);
    }

    // 结束NFT租赁
    function endRental(uint256 tokenId) public {
        Rental storage rental = rentals[tokenId];
        require(rental.active, "NFT is not rented");
        require(block.timestamp >= rental.startTime + rental.duration, "Rental period has not ended");

        _transfer(rental.renter, ownerOf(tokenId), tokenId);
        rental.renter = address(0);
        rental.startTime = 0;
        rental.active = false;
    }

    // 赠送NFT给指定地址
    function giftNFT(address to, uint256 tokenId) public {
        require(ownerOf(tokenId) == msg.sender, "Only the owner can gift the NFT");
        _transfer(msg.sender, to, tokenId);
    }
}
