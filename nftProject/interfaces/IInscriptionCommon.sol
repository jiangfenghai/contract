//SPDX-License-Identifier: MIT

pragma solidity ^0.8.17;

interface IInscriptionCommon {
    /** 铭文 */
    struct Inscription {
        string p;
        string op;
        string tick;
        /** 挂单出售的数量 */
        uint256 amt;
        /** 每张的数量 */
        uint256 limit;
    }

    /** 挂单 */
    struct Order {
        bool exists;
        bytes32 orderId;
        address wrappedNFTContract;
        /** 将铭文包装成NFT的tokenId */
        uint256 tokenId;
        string tokenSymbol;
        address tokenContract;
        // string inscriptionId;
        // uint256 inscriptionNumber;
        Inscription inscription;
        uint256 remainAmount;
        address seller;
        uint256 unitPrice;
        uint256 createTime;
    }

    struct TradeRecord {
        Order order;
        address from;
        address to;
        // list unlist update sold
        string op;
        uint256 time;
    }

    event OrderListed(
        bytes32 orderId,
        address indexed wrappedNFTContract,
        uint256 indexed tokenId,
        string p,
        string op,
        string tick,
        uint256 amt,
        uint256 limit,
        address seller,
        uint256 unitPrice,
        string symbol,
        uint256 createTime
    );

    event OrderUnlisted(
        bytes32 orderId, 
        string p,
        string op,
        string tick,
        uint256 amt,
        uint256 limit,
        address seller,
        uint256 unitPrice,
        string symbol,
        uint256 unlistTime
    );

    event OrderUpdated(
        bytes32 orderId,
        uint256 newUnitPrice,
        string p,
        string op,
        string tick,
        uint256 amt,
        uint256 limit,
        address seller,
        string symbol,
        uint256 updateTime
    );

    event OrderSold(
        bytes32 orderId,
        address buyer,
        address seller,
        string p,
        string op,
        string tick,
        uint256 amt,
        uint256 limit,
        uint256 unitPrice,
        string symbol,
        uint256 soldTime
    );

    event Received(address Sender, uint Value);

    event Wrap(string p, string tick, uint256 amount, address owner, uint256 chainId);

    event UnWrap(string p, string op, string tick, uint256 amount, address owner);
}
