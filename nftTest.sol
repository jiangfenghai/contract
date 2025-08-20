// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC721/extensions/ERC721URIStorage.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

contract FullFeaturedNFT is ERC721URIStorage, Ownable {
    uint256 private _tokenIds;

    // === NFT 售卖 ===
    mapping(uint256 => uint256) public tokenPrices;

    // === 版税 ===
    mapping(uint256 => address) private _creators;
    uint256 public royaltyPercentage = 5;

    // === 交易历史记录 ===
    struct Transaction {
        address seller;
        address buyer;
        uint256 price;
        uint256 timestamp;
    }
    mapping(uint256 => Transaction[]) public transactionHistory;

    // === 拍卖 ===
    struct Auction {
        address seller;
        uint256 minBid;
        uint256 highestBid;
        address highestBidder;
        uint256 endTime;
        bool isActive;
    }
    mapping(uint256 => Auction) public auctions;

    // === 租赁 ===
    struct Rental {
        address renter;
        uint256 rentPrice;
        uint256 startTime;
        uint256 duration;
        bool active;
    }
    mapping(uint256 => Rental) public rentals;

    constructor() ERC721("Full Featured NFT", "FFN") Ownable(msg.sender) {}

    // === 铸造功能 ===
    function mintItem(address to, string memory uri) external returns (uint256) {
        _tokenIds++;
        uint256 tokenId = _tokenIds;
        _safeMint(to, tokenId);
        _setTokenURI(tokenId, uri);
        _creators[tokenId] = msg.sender;
        return tokenId;
    }

    // === 设定价格 ===
    function setTokenPrice(uint256 tokenId, uint256 price) external {
        require(ownerOf(tokenId) == msg.sender, "Only owner can set price");
        tokenPrices[tokenId] = price * 1 ether ;
    }

    // === 设置版税比例 ===
    function setRoyaltyPercentage(uint256 percentage) external onlyOwner {
        require(percentage <= 100, "Must be <= 100");
        royaltyPercentage = percentage;
    }

    // === 购买 NFT（含版税） ===
    function buyNFT(uint256 tokenId) external payable {
        uint256 price = tokenPrices[tokenId] ;
        require(price > 0, "Not for sale");
        require(msg.value == price, "Incorrect amount");

        address seller = ownerOf(tokenId);
        address creator = _creators[tokenId];

        uint256 royalty = (msg.value * royaltyPercentage) / 100;
        uint256 sellerAmount = msg.value - royalty;

        _transfer(seller, msg.sender, tokenId);
        payable(creator).transfer(royalty);
        payable(seller).transfer(sellerAmount);

        tokenPrices[tokenId] = 0;

        transactionHistory[tokenId].push(Transaction({
            seller: seller,
            buyer: msg.sender,
            price: msg.value,
            timestamp: block.timestamp
        }));
    }

    // === 获取交易历史 ===
    function getTokenTransactionHistory(uint256 tokenId) external view returns (Transaction[] memory) {
        return transactionHistory[tokenId];
    }

    // === 拍卖功能 ===
    function startAuction(uint256 tokenId, uint256 minBid, uint256 duration) external {
        require(ownerOf(tokenId) == msg.sender, "Not owner");
        require(!auctions[tokenId].isActive, "Auction active");

        auctions[tokenId] = Auction({
            seller: msg.sender,
            minBid: minBid,
            highestBid: 0,
            highestBidder: address(0),
            endTime: block.timestamp + duration,
            isActive: true
        });
    }

    //竞拍
    function placeBid(uint256 tokenId) external payable {
        Auction storage auction = auctions[tokenId];
        require(auction.isActive, "No auction");
        require(block.timestamp < auction.endTime, "Ended");
        require(msg.value > auction.minBid && msg.value > auction.highestBid, "Low bid");

        if (auction.highestBidder != address(0)) {
            payable(auction.highestBidder).transfer(auction.highestBid);
        }

        auction.highestBid = msg.value;
        auction.highestBidder = msg.sender;
    }
   //结束拍卖
    function endAuction(uint256 tokenId) external {
        Auction storage auction = auctions[tokenId];
        require(auction.isActive, "No auction");
        require(block.timestamp >= auction.endTime, "Not ended");

        auction.isActive = false;

        if (auction.highestBidder != address(0)) {
            _transfer(auction.seller, auction.highestBidder, tokenId);
            payable(auction.seller).transfer(auction.highestBid);
        }
    }

    // === 租赁功能 ===
    function createRental(uint256 tokenId, uint256 rentPrice, uint256 duration) external {
        require(ownerOf(tokenId) == msg.sender, "Not owner");
        require(!rentals[tokenId].active, "Already rented");

        rentals[tokenId] = Rental({
            renter: address(0),
            rentPrice: rentPrice,
            startTime: 0,
            duration: duration,
            active: true
        });
    }
     //开始租借
    function rentNFT(uint256 tokenId) external payable {
        Rental storage rental = rentals[tokenId];
        require(rental.active && rental.renter == address(0), "Not available");
        require(msg.value == rental.rentPrice, "Incorrect rent");

        rental.renter = msg.sender;
        rental.startTime = block.timestamp;
        _transfer(ownerOf(tokenId), msg.sender, tokenId);
        payable(ownerOf(tokenId)).transfer(msg.value);
    }
    //结束租借
    function endRental(uint256 tokenId) external {
        Rental storage rental = rentals[tokenId];
        require(rental.active && rental.renter != address(0), "Not rented");
        require(block.timestamp >= rental.startTime + rental.duration, "Not yet");

        _transfer(rental.renter, ownerOf(tokenId), tokenId);
        rental.renter = address(0);
        rental.active = false;
    }
    // === 赠送功能 ===
    function giftNFT(address to, uint256 tokenId) external {
        require(ownerOf(tokenId) == msg.sender, "Not owner");
        _transfer(msg.sender, to, tokenId);
    }
}
