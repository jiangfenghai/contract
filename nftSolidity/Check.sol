// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/token/ERC721/ERC721.sol"; // 引入 ERC721 标准

// 这是一个简化的、非托管的支票式NFT市场合约。
// 仅包含核心逻辑，用于演示。
contract FractionalNFTMarket is Ownable, ReentrancyGuard ,ERC721 {

    // 结构体，用于存储每个“支票”凭证的详细信息
    struct CheckNFT {
        address seller;         // 卖家的地址
        address tokenContract;  // 托管的代币合约地址
        uint256 totalAmount;    // 托管的代币总数量
        uint256 remainingAmount; // 剩余可供购买的代币数量
        uint256 pricePerUnit;   // 每单位代币的价格
    }

    // 市场手续费，例如 1%
    uint256 public fee = 1;
    // 订单ID计数器，用于生成唯一的凭证ID
    uint256 public orderCounter;
    // 映射：订单ID => CheckNFT结构体
    mapping(uint256 => CheckNFT) public checkNFTs;
    //nft计数器
     uint256 public nextTokenId;
    
    // 支付代币（市场支持的ERC20代币）
    IERC20 public paymentToken;

    // 构造函数：设置支付代币地址
    constructor(address _paymentToken) ERC721("CheckNFT", "CNFT") Ownable(msg.sender) {
        paymentToken = IERC20(_paymentToken);
    }

    /// @notice 卖家创建支票凭证，将代币托管到市场合约
    /// @param _tokenContract 要托管的代币合约地址
    /// @param _totalAmount 托管的总数量
    /// @param _pricePerUnit 每单位代币的价格
    function createCheckNFT(address _tokenContract, uint256 _totalAmount, uint256 _pricePerUnit) external nonReentrant {
        require(_totalAmount > 0, "Amount must be > 0");
        
        IERC20 token = IERC20(_tokenContract);
        // 将代币从卖家转移到市场合约中进行托管
        require(token.transferFrom(msg.sender, address(this), _totalAmount), "Token transfer failed");
   // 创建 NFT 凭证
        uint256 tokenId = nextTokenId;
        _safeMint(address(this), tokenId); // 铸造 NFT 凭证给市场合约自己
        // 创建新的“支票”凭证记录
        orderCounter++;
        checkNFTs[orderCounter] = CheckNFT({
            seller: msg.sender,
            tokenContract: _tokenContract,
            totalAmount: _totalAmount,
            remainingAmount: _totalAmount,
            pricePerUnit: _pricePerUnit
        });
         nextTokenId++;
    }

    /// @notice 买家购买支票凭证中的部分代币
    /// @param _orderId 要购买的凭证ID
    /// @param _partCount 购买的代币数量
    function buyFraction(uint256 _orderId, uint256 _partCount) external nonReentrant {
        CheckNFT storage check = checkNFTs[_orderId];
        require(check.seller != address(0), "Order does not exist");
        require(check.remainingAmount >= _partCount, "Not enough tokens left");
        require(_partCount > 0, "Part count must be > 0");
        // 计算总价和手续费
        uint256 totalCost = _partCount * check.pricePerUnit;
        uint256 feeAmount = (totalCost * fee) / 100;
        uint256 sellerIncome = totalCost - feeAmount;
        // 从买家处转移支付代币
        require(paymentToken.transferFrom(msg.sender, check.seller, sellerIncome), "Payment to seller failed");
        // 将手续费转移到合约，由合约所有者提取
        require(paymentToken.transferFrom(msg.sender, address(this), feeAmount), "Fee transfer failed");
        // 从托管池中转移代币给买家
        IERC20 tokenToTransfer = IERC20(check.tokenContract);
        require(tokenToTransfer.transfer(msg.sender, _partCount), "Token transfer to buyer failed");
        // 更新凭证状态
        check.remainingAmount -= _partCount;
        // 如果代币已全部售罄，销毁凭证
        if (check.remainingAmount == 0) {
            delete checkNFTs[_orderId];
        }
    }
    
    // 此函数允许合约所有者提取市场收取的ERC20手续费
    function withdrawFee() external onlyOwner {
        uint256 balance = paymentToken.balanceOf(address(this));
        require(balance > 0, "No fees to withdraw");
        paymentToken.transfer(msg.sender, balance);
    }
}