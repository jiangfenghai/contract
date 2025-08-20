// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import "./interfaces/INFTWrapFactory.sol";
import "./interfaces/IInscriptionMarket.sol";
import "./interfaces/InscriptionStorageImpl.sol";
import "../Constants.sol";

// import "hardhat/console.sol";

import "hardhat/console.sol";

contract InscriptionMarket is IInscriptionMarket, Ownable, ReentrancyGuard {
    bool isOpen = true;storageContract
    address public storageContract;
    address public nftFactoryContract;
    address public recipientAddress;

    uint256 public fee; // 费率 百分之几

    mapping(address => bool) public withdrawWL; // 提币白名单

    constructor(
        address _storageContract,
        address _nftFactoryContract,
        uint256 _fee,
        address _recipientAddress
    ) payable Ownable(msg.sender) {
        storageContract = _storageContract;
        nftFactoryContract = _nftFactoryContract;
        fee = _fee;
        recipientAddress = _recipientAddress;
    }

    receive() external payable {
        emit Received(msg.sender, msg.value);
    }

    /**
     * @dev 检测是否开启市场，遇到bug时可能是临时暂停状态
     */
    modifier marketGuard() {
        require(isOpen, "Market is being repaired.");
        _;
    }

    /**
     *  @dev 紧急情况可以先关闭市场功能
     */
    function switchMarketStatus(bool status) external onlyOwner {
        isOpen = status;
    }

    function setStorageContract(address newStorageContract) external onlyOwner {
        storageContract = newStorageContract;
    }

    function setNFTFactoryContract(
        address newNFTFactoryContract
    ) external onlyOwner {
        nftFactoryContract = newNFTFactoryContract;
    }

    function setFee(uint256 _fee) public override onlyOwner {
        require(_fee < 100, "%%");
        fee = _fee;
    }

    function setWithdrawWL(address operator, bool status) external onlyOwner {
        withdrawWL[operator] = status;
    }

    function setRecipientAddress(address newRecipient) external onlyOwner {
        recipientAddress = newRecipient;
    }

    function isListed(
        address nftContract,
        uint256 tokenId
    ) external view returns (bool) {
        InscriptionStorageImpl _storageImpl = InscriptionStorageImpl(
            storageContract
        );
        return _storageImpl.isListed(nftContract, tokenId);
    }

    function getOrdersTotal() external view returns (uint256) {
        InscriptionStorageImpl _storageImpl = InscriptionStorageImpl(
            storageContract
        );
        return _storageImpl.getTotal();
    }

    function getVolume() external view returns (uint256) {
        InscriptionStorageImpl _storageImpl = InscriptionStorageImpl(
            storageContract
        );
        return _storageImpl.getVolume();
    }

    function getVolumeByToken(
        address tokenContract
    ) external view returns (uint256) {
        InscriptionStorageImpl _storageImpl = InscriptionStorageImpl(
            storageContract
        );
        return _storageImpl.getVolumeByToken(tokenContract);
    }

    function getTradingCount() external view returns (uint256) {
        InscriptionStorageImpl _storageImpl = InscriptionStorageImpl(
            storageContract
        );
        return _storageImpl.getTradingCount();
    }

    function getUserWrappedInscriptions(
        address owner
    )
        external
        view
        override
        returns (INFTWrapFactory.EthscriptionToNFT[] memory)
    {
        INFTWrapFactory factory = INFTWrapFactory(nftFactoryContract);
        return factory.getUserMintTokens(owner);
    }

    function genOrderId(
        address nftContract,
        uint256 tokenId
    ) public pure override returns (bytes32) {
        return keccak256(abi.encodePacked(nftContract, tokenId));
    }

    function getMyOrders(
        address owner
    ) external view override returns (Order[] memory) {
        InscriptionStorageImpl _storageImpl = InscriptionStorageImpl(
            storageContract
        );
        return _storageImpl.getMyOrders(owner);
    }

    function getOrders(
        uint256 page,
        uint256 pageSize
    ) external view override returns (Order[] memory) {
        InscriptionStorageImpl _storageImpl = InscriptionStorageImpl(
            storageContract
        );
        return _storageImpl.getOrders(page, pageSize);
    }

    /// 挂单出售 需要先授权
    function createOrder(Order calldata order) external override marketGuard {
    // 控制台打印调试信息：标记函数被调用
    console.log('1234');

    // 使用 NFT 合约地址 + tokenId 生成唯一的订单 ID（哈希值）
    bytes32 orderId = genOrderId(order.wrappedNFTContract, order.tokenId);

    // 创建 InscriptionStorageImpl 实例，用于订单数据存储操作
    InscriptionStorageImpl _storageImpl = InscriptionStorageImpl(storageContract);
    
    // 打印存储合约地址做调试
    console.log(address(_storageImpl), "haha");

    // 从存储合约中查询该订单ID是否已存在
    // orders 返回值为元组：exists, orderId, wrappedNFTContract, ...
    (bool exists, , , , , , , , , ) = _storageImpl.orders(orderId);

    // 如果订单已存在，报错：重复挂单
    require(!exists, Constants.REVERT_DUPLICATED_ASK);

    // 获取目标 NFT 合约
    IERC721 erc721nft = IERC721(order.wrappedNFTContract);

    // 确保调用者是 NFT 的所有者
    require(
        erc721nft.ownerOf(order.tokenId) == msg.sender,
        Constants.REVERT_NOT_OWNER
    );

    // 确保 NFT 授权给当前市场合约，否则不能代为转移
    require(
        erc721nft.getApproved(order.tokenId) == address(this) ||
        erc721nft.isApprovedForAll(msg.sender, address(this)),
        Constants.REVERT_NOT_APPROVED
    );

    // 在存储合约中创建订单
    _storageImpl.createOrder(orderId, order);

    // 在存储合约中记录交易事件（比如用于前端显示的“上架记录”）
    _storageImpl.createTradeRecord(
        orderId,
        msg.sender,
        address(0), // 初始买家为空地址，表示还未成交
        Constants.TRADE_EVENT_LIST // 表示“已挂单”类型事件
    );

    // 触发事件，通知外部该订单已创建
    emit OrderListed(
        orderId,
        order.wrappedNFTContract,
        order.tokenId,
        order.inscription.p,
        order.inscription.op,
        order.inscription.tick,
        order.inscription.amt,
        order.inscription.limit,
        msg.sender,
        order.unitPrice,
        order.tokenSymbol,
        order.createTime
    );
}


    function updateOrder(
        bytes32 orderId,
        uint256 unitPrice
    ) external override marketGuard {
        InscriptionStorageImpl _storageImpl = InscriptionStorageImpl(
            storageContract
        );
        (
            bool exists,
            ,
            ,
            ,
            string memory tokenSymbol,
            ,
            Inscription memory inscription,
            address seller,
            ,

        ) = _storageImpl.orders(orderId);
        require(exists, Constants.REVERT_ASK_DOES_NOT_EXIST);
        require(msg.sender == seller, Constants.REVERT_ASK_SELLER_NOT_OWNER);

        _storageImpl.setListPrice(orderId, unitPrice);
        _storageImpl.createTradeRecord(
            orderId,
            msg.sender,
            msg.sender,
            Constants.TRADE_EVENT_UPDATE
        );

        emit OrderUpdated(
            orderId,
            unitPrice,
            inscription.p,
            inscription.op,
            inscription.tick,
            inscription.amt,
            inscription.limit,
            msg.sender,
            tokenSymbol,
            block.timestamp
        );
    }

    function cancelOrder(bytes32 orderId) external override marketGuard {
        InscriptionStorageImpl _storageImpl = InscriptionStorageImpl(
            storageContract
        );
        (
            bool exists,
            ,
            ,
            ,
            string memory tokenSymbol,
            ,
            Inscription memory inscription,
            address seller,
            uint256 unitPrice,

        ) = _storageImpl.orders(orderId);
        require(exists, Constants.REVERT_ASK_DOES_NOT_EXIST);
        require(seller == msg.sender, Constants.REVERT_ASK_SELLER_NOT_OWNER);

        _storageImpl.createTradeRecord(
            orderId,
            msg.sender,
            msg.sender,
            Constants.TRADE_EVENT_UNLIST
        );
        _storageImpl.deleteOrder(orderId);

        emit OrderUnlisted(
            orderId,
            inscription.p,
            inscription.op,
            inscription.tick,
            inscription.amt,
            inscription.limit,
            msg.sender,
            unitPrice,
            tokenSymbol,
            block.timestamp
        );
    }

    function acceptOrder(
        bytes32 orderId
    ) external payable override marketGuard {
        InscriptionStorageImpl _storageImpl = InscriptionStorageImpl(
            storageContract
        );
        (
            bool exists,
            ,
            address wrappedNFTContract,
            uint256 tokenId,
            string memory tokenSymbol,
            address tokenContract,
            Inscription memory inscription,
            address seller,
            uint256 unitPrice,

        ) = _storageImpl.orders(orderId);
        require(exists, Constants.REVERT_ASK_DOES_NOT_EXIST);
        require(seller != msg.sender, Constants.REVERT_CANT_ACCEPT_OWN_ASK);

        IERC721 erc721nft = IERC721(wrappedNFTContract);
        require(
            erc721nft.ownerOf(tokenId) == seller,
            Constants.REVERT_ASK_SELLER_NOT_OWNER
        );

        erc721nft.safeTransferFrom(seller, msg.sender, tokenId, new bytes(0));
        uint256 totalPrice = unitPrice * inscription.amt;
        if (tokenContract == address(0)) {
            require(
                msg.value >= totalPrice,
                Constants.REVERT_INSUFFICIENT_VALUE
            );
            payable(seller).transfer(_takeFee(totalPrice));
        } else {
            IERC20 token = IERC20(tokenContract);
            uint256 income = _takeFee(totalPrice);
            uint256 cut = totalPrice - income;
            require(
                token.transferFrom(msg.sender, seller, income),
                "transfer erc20 to seller failed"
            );
            require(
                token.transferFrom(msg.sender, address(this), cut),
                "transfer erc20 to contract failed"
            );
        }

        _storageImpl.createTradeRecord(
            orderId,
            msg.sender,
            seller,
            Constants.TRADE_EVENT_BUY
        );
        _storageImpl.createTradeRecord(
            orderId,
            seller,
            msg.sender,
            Constants.TRADE_EVENT_SOLD
        );
        _storageImpl.deleteOrder(orderId);
        _storageImpl.accumulateVolume(totalPrice, tokenContract);
        _storageImpl.accumulateTradingCount();

        emit OrderSold(
            orderId,
            msg.sender,
            seller,
            inscription.p,
            inscription.op,
            inscription.tick,
            inscription.amt,
            inscription.limit,
            unitPrice,
            tokenSymbol,
            block.timestamp
        );
    }

    function getTradeRecordsByAddress(
        address wallet
    ) external view override returns (TradeRecord[] memory) {
        InscriptionStorageImpl _storageImpl = InscriptionStorageImpl(
            storageContract
        );
        return _storageImpl.getTradeRecordsByAddress(wallet);
    }

    /// @notice Sellers can receive their payment by calling this function.
    function withdraw() external override onlyOwner {
        payable(address(msg.sender)).transfer(address(this).balance);
    }

    function withdrawToken(address tokenContract) external override onlyOwner {
        IERC20 token = IERC20(tokenContract);
        uint256 balance = token.balanceOf(address(this));
        token.transfer(msg.sender, balance);
    }

    function withdrawForWL() external {
        require(withdrawWL[msg.sender], "Not Allowed");
        payable(recipientAddress).transfer(address(this).balance);
    }

    function withdrawTokenForWL(address tokenContract) external {
        require(withdrawWL[msg.sender], "Not Allowed");
        IERC20 token = IERC20(tokenContract);
        uint256 balance = token.balanceOf(address(this));
        token.transfer(recipientAddress, balance);
    }

    /// @dev Hook that is called to collect the fees in FeeCollector extension.
    /// Plain implementation of marketplace (without the FeeCollector extension)
    /// has no fees.
    /// @param totalPrice Total price payable for the trade(s).
    function _takeFee(uint256 totalPrice) internal view returns (uint256) {
        uint256 cut = (totalPrice * fee) / 100;
        return totalPrice - cut;
    }
}
