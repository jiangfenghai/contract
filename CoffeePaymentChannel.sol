// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "./CoffeeToken.sol";
import "./CoffeeShopRegistry.sol";

/**
 * @title CoffeePaymentChannel
 * @dev 咖啡支付通道合约，用于实现状态通道支付咖啡订单
 */
contract CoffeePaymentChannel is ReentrancyGuard, AccessControl, Pausable {
    using ECDSA for bytes32;

    // Roles
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant OPERATOR_ROLE = keccak256("OPERATOR_ROLE");
    bytes32 public constant SHOP_REGISTRY_ROLE = keccak256("SHOP_REGISTRY_ROLE");

    // 相关合约
    CoffeeToken public coffeeToken;
    CoffeeShopRegistry public shopRegistry;
    
    // 通道状态枚举
    enum ChannelState { INACTIVE, OPEN, DISPUTED, CLOSED }
    
    // 支付通道结构
    struct Channel {
        address customer;          // 顾客地址
        address shop;              // 咖啡店地址
        uint256 deposit;           // 顾客存款
        uint256 spent;             // 已花费金额
        uint256 openedAt;          // 通道打开时间
        uint256 expiresAt;         // 通道过期时间
        ChannelState state;        // 通道状态
        bytes32 disputeId;         // 争议ID
    }
    
    // 争议结构
    struct Dispute {
        bytes32 channelId;         // 通道ID
        uint256 customerAmount;    // 顾客声称应支付金额
        uint256 shopAmount;        // 咖啡店声称应支付金额
        uint256 timestamp;         // 争议提交时间
        bool resolved;             // 是否已解决
    }
    
    // 通道和争议映射
    mapping(bytes32 => Channel) public channels;
    mapping(bytes32 => Dispute) public disputes;
    
    // 用户当前活跃通道
    mapping(address => bytes32[]) public userActiveChannels;
    mapping(address => bytes32[]) public shopActiveChannels;
    
    // 用户通道历史记录
    mapping(address => bytes32[]) public userChannelHistory;
    mapping(address => bytes32[]) public shopChannelHistory;
    
    // 常量
    uint256 public constant MIN_DEPOSIT = 1 * 10**18;  // 最小存款1个代币
    uint256 public constant MAX_DEPOSIT = 1000 * 10**18;  // 最大存款1000个代币
    uint256 public constant MIN_DURATION = 1 hours;  // 最短通道时间
    uint256 public constant MAX_DURATION = 30 days;  // 最长通道时间
    uint256 public constant DISPUTE_WINDOW = 3 days;  // 争议窗口期
    
    // 费率及奖励
    uint256 public channelOpenFee = 0.1 * 10**18;  // 开通道费用
    uint256 public disputeFee = 0.5 * 10**18;  // 争议费用
    uint256 public earlyClosePenalty = 5;  // 提前关闭通道的惩罚百分比
    
    // 事件
    event ChannelOpened(
        bytes32 indexed channelId,
        address indexed customer,
        address indexed shop,
        uint256 deposit,
        uint256 expiresAt
    );
    
    event ChannelExtended(
        bytes32 indexed channelId,
        uint256 newExpiresAt,
        uint256 additionalDeposit
    );
    
    event PaymentClaimed(
        bytes32 indexed channelId,
        address indexed shop,
        uint256 amount
    );
    
    event ChannelClosed(
        bytes32 indexed channelId,
        address indexed closer,
        uint256 customerReceived,
        uint256 shopReceived
    );
    
    event DisputeRaised(
        bytes32 indexed disputeId,
        bytes32 indexed channelId,
        address indexed raiser,
        uint256 claimedAmount
    );
    
    event DisputeResolved(
        bytes32 indexed disputeId,
        bytes32 indexed channelId,
        uint256 customerAmount,
        uint256 shopAmount
    );
    
    event FeeUpdated(string feeType, uint256 newFee);
    
    /**
     * @dev 构造函数，初始化咖啡支付通道合约
     * @param _coffeeToken 咖啡代币合约地址
     * @param _shopRegistry 咖啡店注册表合约地址
     * 业务逻辑：
     * 1. 验证传入的咖啡代币合约地址有效（不为零地址）
     * 2. 验证传入的咖啡店注册表合约地址有效（不为零地址）
     * 3. 设置咖啡代币合约引用，以便后续进行代币操作
     * 4. 设置咖啡店注册表合约引用，以便验证店铺信息和更新交易计数
     * 5. 为合约部署者分配默认管理员角色、管理员角色和操作员角色
     * 6. 将合约初始化为暂停状态，防止在设置完成前被使用
     */
    constructor(address _coffeeToken, address _shopRegistry) {
        require(_coffeeToken != address(0), "Invalid token address");
        require(_shopRegistry != address(0), "Invalid registry address");
        
        coffeeToken = CoffeeToken(payable(_coffeeToken));
        shopRegistry = CoffeeShopRegistry(_shopRegistry);
        
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(ADMIN_ROLE, msg.sender);
        _grantRole(OPERATOR_ROLE, msg.sender);
        
        _pause(); // 默认暂停
    }
    
    /**
     * @dev 创建支付通道，允许顾客为特定咖啡店创建支付通道并存入代币
     * @param shop 咖啡店地址
     * @param deposit 存款金额
     * @param duration 通道持续时间（秒）
     * 业务逻辑：
     * 1. 验证合约未被暂停
     * 2. 验证咖啡店地址已注册并处于活跃状态，通过调用注册表合约的isActiveShop方法
     * 3. 验证存款金额在允许范围内（不小于最小存款，不大于最大存款）
     * 4. 验证通道持续时间在允许范围内（不小于最短时间，不大于最长时间）
     * 5. 生成唯一的通道ID，基于顾客地址、店铺地址、当前时间戳和区块号的哈希值
     * 6. 验证该通道ID尚未存在，确保ID的唯一性
     * 7. 如果开通道费用大于0，从顾客地址收取开通道费用，转移到合约地址
     * 8. 从顾客地址收取存款金额的代币，转移到合约地址
     * 9. 创建新的通道记录，包含顾客地址、店铺地址、存款金额、初始已花费金额、打开时间、过期时间、通道状态和争议ID
     * 10. 将通道状态设置为OPEN（开放）
     * 11. 将通道ID添加到顾客和店铺的活跃通道列表中
     * 12. 将通道ID添加到顾客和店铺的历史通道记录中
     * 13. 通过店铺注册表合约增加店铺的交易次数
     * 14. 触发ChannelOpened事件，记录通道创建信息和过期时间
     * 15. 返回生成的通道ID
     */
    function openChannel(address shop, uint256 deposit, uint256 duration) 
        external 
        nonReentrant 
        whenNotPaused 
        returns (bytes32 channelId)
    {
        // 验证咖啡店
        require(shopRegistry.isActiveShop(shop), "Shop not active");
        
        // 验证参数
        require(deposit >= MIN_DEPOSIT, "Deposit too small");
        require(deposit <= MAX_DEPOSIT, "Deposit too large");
        require(duration >= MIN_DURATION, "Duration too short");
        require(duration <= MAX_DURATION, "Duration too long");
        
        // 生成通道ID
        channelId = keccak256(abi.encodePacked(
            msg.sender,
            shop,
            block.timestamp,
            block.number
        ));
        
        // 确保通道ID唯一
        require(channels[channelId].state == ChannelState.INACTIVE, "Channel ID collision");
        
        // 收取开通道费用
        if (channelOpenFee > 0) {
            require(coffeeToken.transferFrom(msg.sender, address(this), channelOpenFee), 
                    "Channel fee transfer failed");
        }
        
        // 转移存款
        require(coffeeToken.transferFrom(msg.sender, address(this), deposit), 
                "Deposit transfer failed");
        
        // 创建通道记录
        channels[channelId] = Channel({
            customer: msg.sender,
            shop: shop,
            deposit: deposit,
            spent: 0,
            openedAt: block.timestamp,
            expiresAt: block.timestamp + duration,
            state: ChannelState.OPEN,
            disputeId: bytes32(0)
        });
        
        // 更新用户活跃通道
        userActiveChannels[msg.sender].push(channelId);
        shopActiveChannels[shop].push(channelId);
        
        // 更新历史记录
        userChannelHistory[msg.sender].push(channelId);
        shopChannelHistory[shop].push(channelId);
        
        // 更新咖啡店交易计数
        shopRegistry.incrementTransactionCount(shop);
        
        emit ChannelOpened(channelId, msg.sender, shop, deposit, block.timestamp + duration);
        
        return channelId;
    }
    
    /**
     * @dev 扩展通道，允许顾客延长通道时间和/或增加存款金额
     * @param channelId 通道ID
     * @param additionalDeposit 追加存款
     * @param additionalTime 追加时间
     * 业务逻辑：
     * 1. 验证合约未被暂停
     * 2. 验证通道状态为OPEN（开放）
     * 3. 验证调用者是通道的顾客
     * 4. 验证通道尚未过期
     * 5. 验证至少有一个更改（追加存款或追加时间大于0）
     * 6. 如果有追加存款，验证新总存款不超过上限
     * 7. 如果有追加存款，从顾客地址收取追加存款金额的代币，转移到合约地址
     * 8. 如果有追加存款，更新通道的存款金额，增加追加存款
     * 9. 如果有追加时间，验证追加时间不超过最大时间限制
     * 10. 如果有追加时间，验证新总时间不超过最大持续时间
     * 11. 如果有追加时间，更新通道的过期时间，增加追加时间
     * 12. 触发ChannelExtended事件，记录通道扩展信息和新过期时间
     */
    function extendChannel(bytes32 channelId, uint256 additionalDeposit, uint256 additionalTime) 
        external 
        nonReentrant 
        whenNotPaused
    {
        Channel storage channel = channels[channelId];
        
        // 验证
        require(channel.state == ChannelState.OPEN, "Channel not open");
        require(channel.customer == msg.sender, "Not channel customer");
        require(channel.expiresAt > block.timestamp, "Channel expired");
        require(additionalDeposit > 0 || additionalTime > 0, "No changes");
        
        // 验证新总存款不超过上限
        if (additionalDeposit > 0) {
            require(channel.deposit + additionalDeposit <= MAX_DEPOSIT, "Deposit too large");
            
            // 转移额外存款
            require(coffeeToken.transferFrom(msg.sender, address(this), additionalDeposit), 
                    "Deposit transfer failed");
                    
            channel.deposit += additionalDeposit;
        }
        
        // 验证新总时间不超过上限
        if (additionalTime > 0) {
            require(additionalTime <= MAX_DURATION, "Additional time too long");
            require(channel.expiresAt + additionalTime - block.timestamp <= MAX_DURATION, 
                    "Total duration too long");
                    
            channel.expiresAt += additionalTime;
        }
        
        emit ChannelExtended(channelId, channel.expiresAt, additionalDeposit);
    }
    
    /**
     * @dev 咖啡店提取已签名的支付，允许咖啡店提取顾客授权的支付金额
     * @param channelId 通道ID
     * @param amount 支付金额
     * @param signature 顾客签名
     * 业务逻辑：
     * 1. 验证合约未被暂停
     * 2. 验证通道状态为OPEN（开放）
     * 3. 验证调用者是通道的店铺
     * 4. 验证支付金额不超过通道存款
     * 5. 验证支付金额大于当前已花费金额
     * 6. 构建支付消息哈希，包含通道ID和支付金额
     * 7. 构建以太坊签名消息哈希，添加前缀以符合以太坊签名标准
     * 8. 从签名中恢复签名者地址
     * 9. 验证签名者是通道的顾客，确保支付由顾客授权
     * 10. 计算本次支付金额（请求金额减去当前已花费金额）
     * 11. 更新通道的已花费金额为请求金额
     * 12. 将本次支付金额的代币从合约地址转账给店铺
     * 13. 通过店铺注册表合约增加店铺的交易次数
     * 14. 触发PaymentClaimed事件，记录支付提取信息
     */
    function claimPayment(bytes32 channelId, uint256 amount, bytes memory signature) 
        external 
        nonReentrant 
        whenNotPaused
    {
        Channel storage channel = channels[channelId];
        
        // 验证
        require(channel.state == ChannelState.OPEN, "Channel not open");
        require(channel.shop == msg.sender, "Not channel shop");
        require(amount <= channel.deposit, "Amount exceeds deposit");
        require(amount > channel.spent, "Amount not larger than spent");
        
        // 验证签名
        bytes32 messageHash = getPaymentMessageHash(channelId, amount);
        bytes32 ethSignedMessageHash = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", messageHash));
        address signer = ECDSA.recover(ethSignedMessageHash, signature);
        require(signer == channel.customer, "Invalid signature");
        
        // 计算本次支付金额
        uint256 paymentAmount = amount - channel.spent;
        
        // 更新通道
        channel.spent = amount;
        
        // 转账给店铺
        require(coffeeToken.channelTransfer(address(this), channel.shop, paymentAmount), 
                "Payment transfer failed");
        
        // 更新咖啡店交易计数
        shopRegistry.incrementTransactionCount(channel.shop);
        
        emit PaymentClaimed(channelId, channel.shop, paymentAmount);
    }
    
    /**
     * @dev 关闭通道，允许通道参与者关闭支付通道并结算资金
     * @param channelId 通道ID
     * 业务逻辑：
     * 1. 验证通道状态为OPEN（开放）
     * 2. 验证调用者是通道的顾客或店铺
     * 3. 确定调用者是否为顾客
     * 4. 确定通道是否已过期
     * 5. 如果是顾客提前关闭且通道未过期且有已花费金额，计算提前关闭惩罚金额
     * 6. 计算店铺应收金额（已花费金额加上可能的惩罚）
     * 7. 计算顾客应退还金额（存款减去店铺应收金额）
     * 8. 将通道状态设置为CLOSED（关闭）
     * 9. 从顾客和店铺的活跃通道列表中移除该通道
     * 10. 如果店铺应收金额大于0，将代币从合约地址转账给店铺
     * 11. 如果顾客应退还金额大于0，将代币从合约地址转账给顾客
     * 12. 触发ChannelClosed事件，记录通道关闭信息、关闭者、顾客收到金额和店铺收到金额
     */
    function closeChannel(bytes32 channelId) 
        external 
        nonReentrant
    {
        Channel storage channel = channels[channelId];
        
        // 验证
        require(channel.state == ChannelState.OPEN, "Channel not open");
        require(channel.customer == msg.sender || channel.shop == msg.sender, 
                "Not channel participant");
        
        bool isCustomer = (msg.sender == channel.customer);
        bool isExpired = (block.timestamp >= channel.expiresAt);
        
        // 如果是顾客提前关闭，收取惩罚
        uint256 penalty = 0;
        if (isCustomer && !isExpired && channel.spent > 0) {
            penalty = (channel.spent * earlyClosePenalty) / 100;
        }
        
        // 计算返还金额
        uint256 shopAmount = channel.spent + penalty;
        uint256 customerAmount = channel.deposit - shopAmount;
        
        // 更新通道状态
        channel.state = ChannelState.CLOSED;
        
        // 从活跃通道列表中移除
        _removeActiveChannel(channel.customer, channelId);
        _removeActiveChannel(channel.shop, channelId);
        
        // 转账
        if (shopAmount > 0) {
            require(coffeeToken.channelTransfer(address(this), channel.shop, shopAmount), 
                    "Shop transfer failed");
        }
        
        if (customerAmount > 0) {
            require(coffeeToken.channelTransfer(address(this), channel.customer, customerAmount), 
                    "Customer transfer failed");
        }
        
        emit ChannelClosed(channelId, msg.sender, customerAmount, shopAmount);
    }
    
    /**
     * @dev 提出争议，允许通道参与者对支付金额提出争议
     * @param channelId 通道ID
     * @param claimedAmount 声称的金额
     * @param signature 对方签名（可选）
     * 业务逻辑：
     * 1. 验证合约未被暂停
     * 2. 验证通道状态为OPEN（开放）
     * 3. 验证调用者是通道的顾客或店铺
     * 4. 验证声称的金额不超过通道存款
     * 5. 确定调用者是否为顾客
     * 6. 如果提供了签名，构建支付消息哈希，包含通道ID和声称金额
     * 7. 如果提供了签名，构建以太坊签名消息哈希，添加前缀以符合以太坊签名标准
     * 8. 如果提供了签名，从签名中恢复签名者地址
     * 9. 如果提供了签名且调用者是顾客，验证签名者是店铺
     * 10. 如果提供了签名且调用者是店铺，验证签名者是顾客
     * 11. 如果争议费用大于0，从调用者地址收取争议费用，转移到合约地址
     * 12. 生成唯一的争议ID，基于通道ID、调用者地址、声称金额和当前时间戳的哈希值
     * 13. 将通道状态设置为DISPUTED（争议中）
     * 14. 将通道的争议ID设置为生成的争议ID
     * 15. 如果调用者是顾客，创建争议记录，设置顾客声称金额和店铺当前已花费金额
     * 16. 如果调用者是店铺，创建争议记录，设置店铺声称金额和顾客应退还金额
     * 17. 设置争议提交时间为当前时间，标记为未解决
     * 18. 触发DisputeRaised事件，记录争议提出信息和声称金额
     */
    function raiseDispute(bytes32 channelId, uint256 claimedAmount, bytes memory signature) 
        external 
        nonReentrant 
        whenNotPaused
    {
        Channel storage channel = channels[channelId];
        
        // 验证
        require(channel.state == ChannelState.OPEN, "Channel not open");
        require(channel.customer == msg.sender || channel.shop == msg.sender, 
                "Not channel participant");
        require(claimedAmount <= channel.deposit, "Amount exceeds deposit");
        
        bool isCustomer = (msg.sender == channel.customer);
        
        // 如果提供了签名，验证其合法性
        if (signature.length > 0) {
            bytes32 messageHash = getPaymentMessageHash(channelId, claimedAmount);
            bytes32 ethSignedMessageHash = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", messageHash));
            address signer = ECDSA.recover(ethSignedMessageHash, signature);
            
            if (isCustomer) {
                require(signer == channel.shop, "Invalid shop signature");
            } else {
                require(signer == channel.customer, "Invalid customer signature");
            }
        }
        
        // 收取争议费用
        if (disputeFee > 0) {
            require(coffeeToken.transferFrom(msg.sender, address(this), disputeFee), 
                    "Dispute fee transfer failed");
        }
        
        // 生成争议ID
        bytes32 disputeId = keccak256(abi.encodePacked(
            channelId,
            msg.sender,
            claimedAmount,
            block.timestamp
        ));
        
        // 更新通道状态
        channel.state = ChannelState.DISPUTED;
        channel.disputeId = disputeId;
        
        // 创建争议记录
        if (isCustomer) {
            disputes[disputeId] = Dispute({
                channelId: channelId,
                customerAmount: claimedAmount,
                shopAmount: channel.spent,
                timestamp: block.timestamp,
                resolved: false
            });
        } else {
            disputes[disputeId] = Dispute({
                channelId: channelId,
                customerAmount: channel.deposit - claimedAmount,
                shopAmount: claimedAmount,
                timestamp: block.timestamp,
                resolved: false
            });
        }
        
        emit DisputeRaised(disputeId, channelId, msg.sender, claimedAmount);
    }
    
    /**
     * @dev 响应争议，允许通道另一方响应已提出的争议
     * @param disputeId 争议ID
     * @param counterAmount 反方声称的金额
     * 业务逻辑：
     * 1. 验证合约未被暂停
     * 2. 验证争议尚未解决
     * 3. 验证通道状态为DISPUTED（争议中）
     * 4. 验证争议ID与通道的争议ID匹配
     * 5. 确定调用者是否为顾客
     * 6. 验证调用者是正确的响应方（如果提出争议的是顾客，则响应方应为店铺，反之亦然）
     * 7. 如果调用者是顾客，更新争议的顾客声称金额
     * 8. 如果调用者是店铺，更新争议的店铺声称金额
     * 9. 检查双方声称金额是否一致，如果一致则自动解决争议
     */
    function respondToDispute(bytes32 disputeId, uint256 counterAmount) 
        external 
        nonReentrant 
        whenNotPaused
    {
        Dispute storage dispute = disputes[disputeId];
        Channel storage channel = channels[dispute.channelId];
        
        // 验证
        require(!dispute.resolved, "Dispute already resolved");
        require(channel.state == ChannelState.DISPUTED, "Channel not disputed");
        require(channel.disputeId == disputeId, "Dispute ID mismatch");
        
        bool isCustomer = (msg.sender == channel.customer);
        require(
            (isCustomer && channel.customer != tx.origin) || 
            (!isCustomer && channel.shop != tx.origin), 
            "Wrong responder"
        );
        
        // 更新争议金额
        if (isCustomer) {
            dispute.customerAmount = counterAmount;
        } else {
            dispute.shopAmount = counterAmount;
        }
        
        // 检查是否可以自动解决
        if (dispute.customerAmount == dispute.shopAmount) {
            _resolveDispute(disputeId);
        }
    }
    
    /**
     * @dev 解决争议，允许操作员角色解决通道争议
     * @param disputeId 争议ID
     * @param customerAmount 分配给顾客的金额
     * @param shopAmount 分配给店铺的金额
     * 业务逻辑：
     * 1. 验证调用者具有操作员角色
     * 2. 验证争议尚未解决
     * 3. 验证通道状态为DISPUTED（争议中）
     * 4. 验证分配给顾客和店铺的总金额不超过通道存款
     * 5. 更新争议的顾客和店铺分配金额
     * 6. 调用内部函数解决争议，执行资金分配和通道关闭
     */
    function resolveDispute(bytes32 disputeId, uint256 customerAmount, uint256 shopAmount) 
        external 
        onlyRole(OPERATOR_ROLE) 
        nonReentrant
    {
        Dispute storage dispute = disputes[disputeId];
        Channel storage channel = channels[dispute.channelId];
        
        // 验证
        require(!dispute.resolved, "Dispute already resolved");
        require(channel.state == ChannelState.DISPUTED, "Channel not disputed");
        require(customerAmount + shopAmount <= channel.deposit, "Amounts exceed deposit");
        
        // 更新争议金额
        dispute.customerAmount = customerAmount;
        dispute.shopAmount = shopAmount;
        
        // 解决争议
        _resolveDispute(disputeId);
    }
    
    /**
     * @dev 结束过期争议，允许任何人结束已过争议窗口期的争议
     * @param disputeId 争议ID
     * 业务逻辑：
     * 1. 验证争议尚未解决
     * 2. 验证通道状态为DISPUTED（争议中）
     * 3. 验证当前时间已超过争议提交时间加上争议窗口期
     * 4. 设置默认解决方案，将通道存款平均分配给顾客和店铺
     * 5. 调用内部函数解决争议，执行资金分配和通道关闭
     */
    function settleExpiredDispute(bytes32 disputeId) 
        external 
        nonReentrant
    {
        Dispute storage dispute = disputes[disputeId];
        Channel storage channel = channels[dispute.channelId];
        
        // 验证
        require(!dispute.resolved, "Dispute already resolved");
        require(channel.state == ChannelState.DISPUTED, "Channel not disputed");
        require(block.timestamp >= dispute.timestamp + DISPUTE_WINDOW, "Dispute window not passed");
        
        // 使用50/50分割作为默认解决方案
        dispute.customerAmount = channel.deposit / 2;
        dispute.shopAmount = channel.deposit - dispute.customerAmount;
        
        // 解决争议
        _resolveDispute(disputeId);
    }
    
    /**
     * @dev 提取手续费和未领取的资金，允许管理员角色提取合约中的代币
     * @param token 代币地址
     * @param amount 提取金额
     * @param recipient 接收者地址
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 验证接收者地址有效（不为零地址）
     * 3. 如果提取的是咖啡代币，使用咖啡代币合约的转账方法将指定金额从合约地址转到接收者地址
     * 4. 如果提取的是其他代币，使用标准ERC20转账方法将指定金额从合约地址转到接收者地址
     */
    function withdrawFees(address token, uint256 amount, address recipient) 
        external 
        onlyRole(ADMIN_ROLE) 
        nonReentrant
    {
        require(recipient != address(0), "Invalid recipient");
        
        if (token == address(coffeeToken)) {
            require(coffeeToken.transfer(recipient, amount), "Transfer failed");
        } else {
            // 提取其他可能误发到合约的代币
            require(IERC20(token).transfer(recipient, amount), "Transfer failed");
        }
    }
    
    /**
     * @dev 设置开通道费用，允许管理员角色更新开通道费用
     * @param newFee 新费用
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 更新开通道费用为新值
     * 3. 触发FeeUpdated事件，记录开通道费用更新信息
     */
    function setChannelOpenFee(uint256 newFee) 
        external 
        onlyRole(ADMIN_ROLE)
    {
        channelOpenFee = newFee;
        emit FeeUpdated("channelOpenFee", newFee);
    }
    
    /**
     * @dev 设置争议费用，允许管理员角色更新争议费用
     * @param newFee 新费用
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 更新争议费用为新值
     * 3. 触发FeeUpdated事件，记录争议费用更新信息
     */
    function setDisputeFee(uint256 newFee) 
        external 
        onlyRole(ADMIN_ROLE)
    {
        disputeFee = newFee;
        emit FeeUpdated("disputeFee", newFee);
    }
    
    /**
     * @dev 设置提前关闭惩罚比例，允许管理员角色更新提前关闭惩罚比例
     * @param newPenalty 新惩罚比例（百分比）
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 验证新惩罚比例不超过20%
     * 3. 更新提前关闭惩罚比例为新值
     * 4. 触发FeeUpdated事件，记录提前关闭惩罚比例更新信息
     */
    function setEarlyClosePenalty(uint256 newPenalty) 
        external 
        onlyRole(ADMIN_ROLE)
    {
        require(newPenalty <= 20, "Penalty too high"); // 最高20%
        earlyClosePenalty = newPenalty;
        emit FeeUpdated("earlyClosePenalty", newPenalty);
    }
    
    /**
     * @dev 暂停合约，允许管理员角色暂停合约功能
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 调用内部函数暂停合约，禁用某些功能如创建通道和支付提取
     */
    function pause() 
        external 
        onlyRole(ADMIN_ROLE)
    {
        _pause();
    }
    
    /**
     * @dev 取消暂停，允许管理员角色恢复合约功能
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 调用内部函数恢复合约，重新启用被暂停的功能
     */
    function unpause() 
        external 
        onlyRole(ADMIN_ROLE)
    {
        _unpause();
    }
    
    /**
     * @dev 获取咖啡店当前活跃通道数量，允许任何人获取特定咖啡店的活跃通道数量
     * @param shop 咖啡店地址
     * @return 活跃通道数量
     * 业务逻辑：
     * 1. 返回指定咖啡店的活跃通道列表长度
     */
    function getShopActiveChannelCount(address shop) 
        external 
        view 
        returns (uint256)
    {
        return shopActiveChannels[shop].length;
    }
    
    /**
     * @dev 获取用户当前活跃通道数量，允许任何人获取特定用户的活跃通道数量
     * @param user 用户地址
     * @return 活跃通道数量
     * 业务逻辑：
     * 1. 返回指定用户的活跃通道列表长度
     */
    function getUserActiveChannelCount(address user) 
        external 
        view 
        returns (uint256)
    {
        return userActiveChannels[user].length;
    }
    
    /**
     * @dev 获取用户历史通道数量，允许任何人获取特定用户的历史通道数量
     * @param user 用户地址
     * @return 历史通道数量
     * 业务逻辑：
     * 1. 返回指定用户的历史通道记录列表长度
     */
    function getUserChannelHistoryCount(address user) 
        external 
        view 
        returns (uint256)
    {
        return userChannelHistory[user].length;
    }
    
    /**
     * @dev 获取咖啡店历史通道数量，允许任何人获取特定咖啡店的历史通道数量
     * @param shop 咖啡店地址
     * @return 历史通道数量
     * 业务逻辑：
     * 1. 返回指定咖啡店的历史通道记录列表长度
     */
    function getShopChannelHistoryCount(address shop) 
        external 
        view 
        returns (uint256)
    {
        return shopChannelHistory[shop].length;
    }
    
    /**
     * @dev 获取用户活跃通道，允许任何人获取特定用户的活跃通道ID列表（分页）
     * @param user 用户地址
     * @param startIndex 起始索引
     * @param count 数量
     * @return 通道ID数组
     * 业务逻辑：
     * 1. 获取指定用户的活跃通道列表
     * 2. 计算分页结束索引，确保不超过列表长度
     * 3. 创建结果数组，遍历活跃通道列表，从起始索引开始获取指定数量的通道ID
     * 4. 返回活跃通道ID数组
     */
    function getUserActiveChannels(address user, uint256 startIndex, uint256 count) 
        external 
        view 
        returns (bytes32[] memory)
    {
        bytes32[] storage userChannels = userActiveChannels[user];
        uint256 endIndex = _min(startIndex + count, userChannels.length);
        
        bytes32[] memory result = new bytes32[](endIndex - startIndex);
        for (uint256 i = startIndex; i < endIndex; i++) {
            result[i - startIndex] = userChannels[i];
        }
        
        return result;
    }
    
    /**
     * @dev 获取咖啡店活跃通道，允许任何人获取特定咖啡店的活跃通道ID列表（分页）
     * @param shop 咖啡店地址
     * @param startIndex 起始索引
     * @param count 数量
     * @return 通道ID数组
     * 业务逻辑：
     * 1. 获取指定咖啡店的活跃通道列表
     * 2. 计算分页结束索引，确保不超过列表长度
     * 3. 创建结果数组，遍历活跃通道列表，从起始索引开始获取指定数量的通道ID
     * 4. 返回活跃通道ID数组
     */
    function getShopActiveChannels(address shop, uint256 startIndex, uint256 count) 
        external 
        view 
        returns (bytes32[] memory)
    {
        bytes32[] storage shopChannels = shopActiveChannels[shop];
        uint256 endIndex = _min(startIndex + count, shopChannels.length);
        
        bytes32[] memory result = new bytes32[](endIndex - startIndex);
        for (uint256 i = startIndex; i < endIndex; i++) {
            result[i - startIndex] = shopChannels[i];
        }
        
        return result;
    }
    
    /**
     * @dev 获取支付消息哈希，允许任何人获取特定通道和金额的支付消息哈希
     * @param channelId 通道ID
     * @param amount 支付金额
     * @return 消息哈希
     * 业务逻辑：
     * 1. 构建支付消息哈希，包含通道ID和支付金额
     * 2. 返回计算得到的哈希值
     */
    function getPaymentMessageHash(bytes32 channelId, uint256 amount) 
        public 
        pure 
        returns (bytes32)
    {
        return keccak256(abi.encodePacked(channelId, amount));
    }
    
    /**
     * @dev 验证支付签名，允许任何人验证特定通道和金额的支付签名是否有效
     * @param channelId 通道ID
     * @param amount 支付金额
     * @param signature 签名
     * @param expectedSigner 预期签名者
     * @return 签名是否有效
     * 业务逻辑：
     * 1. 构建支付消息哈希，包含通道ID和支付金额
     * 2. 构建以太坊签名消息哈希，添加前缀以符合以太坊签名标准
     * 3. 从签名中恢复签名者地址
     * 4. 比较恢复的签名者地址与预期签名者地址是否一致
     * 5. 返回签名验证结果
     */
    function verifySignature(bytes32 channelId, uint256 amount, bytes memory signature, address expectedSigner) 
        external 
        pure 
        returns (bool)
    {
        bytes32 messageHash = getPaymentMessageHash(channelId, amount);
        bytes32 ethSignedMessageHash = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", messageHash));
        address signer = ECDSA.recover(ethSignedMessageHash, signature);
        return signer == expectedSigner;
    }
    
    /**
     * @dev 内部函数：解决争议，执行争议解决和资金分配
     * @param disputeId 争议ID
     * 业务逻辑：
     * 1. 标记争议为已解决
     * 2. 将通道状态设置为CLOSED（关闭）
     * 3. 更新通道的已花费金额为争议中店铺的分配金额
     * 4. 从顾客和店铺的活跃通道列表中移除该通道
     * 5. 如果店铺分配金额大于0，将代币从合约地址转账给店铺
     * 6. 如果顾客分配金额大于0，将代币从合约地址转账给顾客
     * 7. 触发DisputeResolved事件，记录争议解决信息、通道ID、顾客分配金额和店铺分配金额
     */
    function _resolveDispute(bytes32 disputeId) internal {
        Dispute storage dispute = disputes[disputeId];
        Channel storage channel = channels[dispute.channelId];
        
        // 标记争议为已解决
        dispute.resolved = true;
        
        // 更新通道状态
        channel.state = ChannelState.CLOSED;
        channel.spent = dispute.shopAmount;
        
        // 从活跃通道列表中移除
        _removeActiveChannel(channel.customer, dispute.channelId);
        _removeActiveChannel(channel.shop, dispute.channelId);
        
        // 转账
        if (dispute.shopAmount > 0) {
            require(coffeeToken.channelTransfer(address(this), channel.shop, dispute.shopAmount), 
                    "Shop transfer failed");
        }
        
        if (dispute.customerAmount > 0) {
            require(coffeeToken.channelTransfer(address(this), channel.customer, dispute.customerAmount), 
                    "Customer transfer failed");
        }
        
        emit DisputeResolved(disputeId, dispute.channelId, dispute.customerAmount, dispute.shopAmount);
    }
    
    /**
     * @dev 内部函数：从活跃通道列表中移除通道，从指定用户的活跃通道列表中移除特定通道
     * @param user 用户地址
     * @param channelId 通道ID
     * 业务逻辑：
     * 1. 获取指定用户的活跃通道列表
     * 2. 遍历列表，找到要移除的通道ID
     * 3. 用列表最后一个元素替换要移除的元素
     * 4. 删除列表最后一个元素，完成移除操作
     */
    function _removeActiveChannel(address user, bytes32 channelId) internal {
        bytes32[] storage userChannels = userActiveChannels[user];
        for (uint256 i = 0; i < userChannels.length; i++) {
            if (userChannels[i] == channelId) {
                // 用最后一个元素替换要删除的元素，然后删除最后一个元素
                userChannels[i] = userChannels[userChannels.length - 1];
                userChannels.pop();
                break;
            }
        }
    }
    
    /**
     * @dev 内部函数：返回两个数字中的较小值，计算两个数字中的较小值
     * @param a 第一个数字
     * @param b 第二个数字
     * @return 较小值
     * 业务逻辑：
     * 1. 比较两个输入数字
     * 2. 返回较小的数字
     */
    function _min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }
} 