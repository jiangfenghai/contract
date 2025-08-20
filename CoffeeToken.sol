// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";

/**
 * @title CoffeeToken
 * @dev ERC20代币，用于咖啡支付系统
 */
contract CoffeeToken is ERC20, ERC20Burnable, AccessControl, Pausable {
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");
    bytes32 public constant BURNER_ROLE = keccak256("BURNER_ROLE");
    bytes32 public constant PAYMENT_CONTRACT_ROLE = keccak256("PAYMENT_CONTRACT_ROLE");
    
    // 最大供应量
    uint256 public constant MAX_SUPPLY = 100000000 * 10**18; // 1亿代币
    
    // 当前已铸造总量
    uint256 public totalMinted = 0;
    
    // 代币价格（1 ETH兑换的代币数量）
    uint256 public exchangeRate = 1000;
    
    // 支付通道合约地址
    address public paymentChannelAddress;
    
    // 交易手续费（千分之五）
    uint256 public feeRate = 5; // 0.5%
    uint256 public constant FEE_DENOMINATOR = 1000;
    
    // 手续费接收地址
    address public feeCollector;
    
    // 事件
    event TokensPurchased(address indexed buyer, uint256 ethAmount, uint256 tokenAmount);
    event TokensRedeemed(address indexed redeemer, uint256 tokenAmount, uint256 ethAmount);
    event ExchangeRateUpdated(uint256 oldRate, uint256 newRate);
    event FeeRateUpdated(uint256 newFeeRate);
    event FeeCollectorUpdated(address indexed newFeeCollector);
    event PaymentChannelAddressUpdated(address indexed newAddress);
    
    /**
     * @dev 构造函数，初始化代币合约并设置初始供应量和角色权限
     * @param initialSupply 初始供应量
     * 业务逻辑：
     * 1. 验证初始供应量不超过最大供应量限制
     * 2. 为合约部署者分配管理员、铸造者、暂停者和销毁者角色
     * 3. 设置手续费收集者为部署者地址
     * 4. 铸造初始供应量的代币给部署者
     * 5. 更新已铸造代币总量
     */
    constructor(uint256 initialSupply) ERC20("Coffee Token", "COFFEE") {
        require(initialSupply <= MAX_SUPPLY, "Initial supply exceeds maximum");
        
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);
        _grantRole(PAUSER_ROLE, msg.sender);
        _grantRole(BURNER_ROLE, msg.sender);
        _grantRole(PAYMENT_CONTRACT_ROLE, msg.sender);
        
        feeCollector = msg.sender;
        
        _mint(msg.sender, initialSupply);
        totalMinted = initialSupply;
    }
    
    /**
     * @dev 直接购买代币，允许用户通过发送ETH购买CoffeeToken
     * 业务逻辑：
     * 1. 验证用户发送的ETH数量大于0
     * 2. 根据当前兑换率计算用户将获得的代币数量
     * 3. 验证铸造后的总供应量不会超过最大供应量限制
     * 4. 铸造计算出的代币数量给用户
     * 5. 更新已铸造代币总量
     * 6. 触发TokensPurchased事件，记录购买详情
     */
    function buyTokens() external payable whenNotPaused {
        require(msg.value > 0, "ETH amount must be greater than 0");
        
        uint256 tokenAmount = msg.value * exchangeRate;
        require(totalMinted + tokenAmount <= MAX_SUPPLY, "Would exceed max supply");
        
        _mint(msg.sender, tokenAmount);
        totalMinted += tokenAmount;
        
        emit TokensPurchased(msg.sender, msg.value, tokenAmount);
    }
    
    /**
     * @dev 赎回代币换取ETH，允许用户将CoffeeToken兑换回ETH
     * @param amount 要赎回的代币数量
     * 业务逻辑：
     * 1. 验证用户请求赎回的代币数量大于0
     * 2. 验证用户拥有足够数量的代币进行赎回
     * 3. 根据当前兑换率计算用户将获得的ETH数量
     * 4. 验证合约拥有足够ETH进行支付
     * 5. 销毁用户指定数量的代币
     * 6. 向用户转账计算出的ETH数量
     * 7. 触发TokensRedeemed事件，记录赎回详情
     */
    function redeemTokens(uint256 amount) external whenNotPaused {
        require(amount > 0, "Amount must be greater than 0");
        require(balanceOf(msg.sender) >= amount, "Insufficient token balance");
        
        uint256 ethAmount = amount / exchangeRate;
        require(address(this).balance >= ethAmount, "Insufficient ETH in contract");
        
        _burn(msg.sender, amount);
        
        payable(msg.sender).transfer(ethAmount);
        
        emit TokensRedeemed(msg.sender, amount, ethAmount);
    }
    
    /**
     * @dev 铸造代币，允许具有铸造者角色的地址铸造新代币
     * @param to 接收地址
     * @param amount 铸造数量
     * 业务逻辑：
     * 1. 验证调用者具有铸造者角色
     * 2. 验证铸造后的总供应量不会超过最大供应量限制
     * 3. 铸造指定数量的代币给指定地址
     * 4. 更新已铸造代币总量
     */
    function mint(address to, uint256 amount) external onlyRole(MINTER_ROLE) {
        require(totalMinted + amount <= MAX_SUPPLY, "Would exceed max supply");
        
        _mint(to, amount);
        totalMinted += amount;
    }
    
    /**
     * @dev 奖励用户代币，允许具有铸造者角色的地址向用户发放奖励代币
     * @param to 接收地址
     * @param amount 奖励数量
     * 业务逻辑：
     * 1. 验证调用者具有铸造者角色
     * 2. 验证接收地址有效
     * 3. 验证奖励数量大于0
     * 4. 验证铸造后的总供应量不会超过最大供应量限制
     * 5. 铸造指定数量的代币作为奖励给指定地址
     * 6. 更新已铸造代币总量
     */
    function reward(address to, uint256 amount) external onlyRole(MINTER_ROLE) {
        require(to != address(0), "Invalid address");
        require(amount > 0, "Amount must be greater than 0");
        require(totalMinted + amount <= MAX_SUPPLY, "Would exceed max supply");
        
        _mint(to, amount);
        totalMinted += amount;
    }
    
    /**
     * @dev 设置兑换比率，允许管理员角色更新ETH与代币的兑换率
     * @param newRate 新兑换比率
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 验证新的兑换率大于0
     * 3. 记录当前兑换率
     * 4. 更新兑换率为新值
     * 5. 触发ExchangeRateUpdated事件，记录兑换率变更详情
     */
    function setExchangeRate(uint256 newRate) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(newRate > 0, "Rate must be greater than 0");
        
        uint256 oldRate = exchangeRate;
        exchangeRate = newRate;
        
        emit ExchangeRateUpdated(oldRate, newRate);
    }
    
    /**
     * @dev 提取ETH，允许管理员角色从合约中提取ETH
     * @param amount 提取数量
     * @param recipient 接收地址
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 验证接收地址有效
     * 3. 验证提取数量大于0
     * 4. 验证合约拥有足够ETH进行提取
     * 5. 向指定接收地址转账指定数量的ETH
     */
    function withdrawETH(uint256 amount, address payable recipient) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(recipient != address(0), "Invalid recipient");
        require(amount > 0, "Amount must be greater than 0");
        require(address(this).balance >= amount, "Insufficient balance");
        
        recipient.transfer(amount);
    }
    
    /**
     * @dev 暂停合约，允许具有暂停者角色的地址暂停合约功能
     * 业务逻辑：
     * 1. 验证调用者具有暂停者角色
     * 2. 调用内部函数暂停合约，禁用某些功能如转账、购买和赎回代币
     */
    function pause() external onlyRole(PAUSER_ROLE) {
        _pause();
    }
    
    /**
     * @dev 恢复合约，允许具有暂停者角色的地址恢复合约功能
     * 业务逻辑：
     * 1. 验证调用者具有暂停者角色
     * 2. 调用内部函数恢复合约，重新启用被暂停的功能
     */
    function unpause() external onlyRole(PAUSER_ROLE) {
        _unpause();
    }
    
    /**
     * @dev 设置手续费率，允许管理员角色更新交易手续费率
     * @param newFeeRate 新的手续费率
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 验证新的手续费率不超过上限（5%）
     * 3. 更新手续费率为新值
     * 4. 触发FeeRateUpdated事件，记录手续费率变更详情
     */
    function setFeeRate(uint256 newFeeRate) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(newFeeRate <= 50, "Fee rate too high"); // 最高5%
        feeRate = newFeeRate;
        emit FeeRateUpdated(newFeeRate);
    }
    
    /**
     * @dev 设置手续费接收地址，允许管理员角色更新手续费收集地址
     * @param newFeeCollector 新的手续费接收地址
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 验证新的手续费收集地址有效
     * 3. 更新手续费收集地址为新值
     * 4. 触发FeeCollectorUpdated事件，记录手续费收集地址变更详情
     */
    function setFeeCollector(address newFeeCollector) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(newFeeCollector != address(0), "Invalid address");
        feeCollector = newFeeCollector;
        emit FeeCollectorUpdated(newFeeCollector);
    }
    
    /**
     * @dev 设置支付通道合约地址，允许管理员角色更新支付通道合约地址
     * @param newPaymentChannelAddress 新的支付通道合约地址
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 验证新的支付通道合约地址有效
     * 3. 更新支付通道合约地址为新值
     * 4. 为新地址授予PAYMENT_CONTRACT_ROLE角色
     * 5. 触发PaymentChannelAddressUpdated事件，记录支付通道地址变更详情
     */
    function setPaymentChannelAddress(address newPaymentChannelAddress) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(newPaymentChannelAddress != address(0), "Invalid address");
        paymentChannelAddress = newPaymentChannelAddress;
        _grantRole(PAYMENT_CONTRACT_ROLE, newPaymentChannelAddress);
        emit PaymentChannelAddressUpdated(newPaymentChannelAddress);
    }
    
    /**
     * @dev 支付通道代币转账，允许支付通道合约或具有PAYMENT_CONTRACT_ROLE角色的地址进行无手续费转账
     * @param from 发送方地址
     * @param to 接收方地址
     * @param amount 转账金额
     * @return 是否成功
     * 业务逻辑：
     * 1. 验证调用者是支付通道合约或具有PAYMENT_CONTRACT_ROLE角色
     * 2. 执行代币转账，从发送方地址转账指定数量的代币到接收方地址
     * 3. 返回转账成功标志
     */
    function channelTransfer(address from, address to, uint256 amount) external returns (bool) {
        require(msg.sender == paymentChannelAddress || hasRole(PAYMENT_CONTRACT_ROLE, msg.sender), 
                "Only payment channel can call");
        _transfer(from, to, amount);
        return true;
    }
    
    /**
     * @dev 返回当前手续费率，允许任何人查看当前的手续费率
     * @return 当前手续费率
     * 业务逻辑：
     * 1. 返回当前存储的手续费率值
     */
    function getCurrentFeeRate() external view returns (uint256) {
        return feeRate;
    }
    
    /**
     * @dev 计算手续费，允许任何人计算特定金额的手续费
     * @param amount 金额
     * @return 手续费金额
     * 业务逻辑：
     * 1. 根据当前手续费率和输入金额计算手续费
     * 2. 返回计算出的手续费金额
     */
    function calculateFee(uint256 amount) external view returns (uint256) {
        return (amount * feeRate) / FEE_DENOMINATOR;
    }
    
    /**
     * @dev 覆盖transfer函数以支持暂停功能和手续费，允许用户在合约未暂停时进行代币转账并收取手续费
     * 业务逻辑：
     * 1. 验证合约未被暂停
     * 2. 如果接收方是支付通道合约，则不收取手续费，直接执行转账
     * 3. 否则，计算转账金额的手续费
     * 4. 计算扣除手续费后的净转账金额
     * 5. 执行净金额的转账给接收方
     * 6. 如果手续费大于0且转账成功，则将手续费转账给手续费收集地址
     * 7. 返回转账成功标志
     */
    function transfer(address recipient, uint256 amount) public override whenNotPaused returns (bool) {
        // 如果接收方是支付通道，不收取手续费
        if (recipient == paymentChannelAddress) {
            return super.transfer(recipient, amount);
        }
        
        // 计算手续费
        uint256 fee = (amount * feeRate) / FEE_DENOMINATOR;
        uint256 netAmount = amount - fee;
        
        // 转账
        bool success = super.transfer(recipient, netAmount);
        
        // 收取手续费
        if (fee > 0 && success) {
            super.transfer(feeCollector, fee);
        }
        
        return success;
    }
    
    /**
     * @dev 覆盖transferFrom函数以支持暂停功能和手续费，允许用户在合约未暂停时从其他地址转账代币并收取手续费
     * 业务逻辑：
     * 1. 验证合约未被暂停
     * 2. 如果接收方或发送方是支付通道合约，或调用者是支付通道合约，则不收取手续费，直接执行转账
     * 3. 否则，计算转账金额的手续费
     * 4. 计算扣除手续费后的净转账金额
     * 5. 执行净金额的转账从发送方到接收方
     * 6. 如果手续费大于0且转账成功，则将手续费从发送方转账给手续费收集地址
     * 7. 返回转账成功标志
     */
    function transferFrom(address sender, address recipient, uint256 amount) public override whenNotPaused returns (bool) {
        // 如果接收方是支付通道或发送方是支付通道，不收取手续费
        if (recipient == paymentChannelAddress || sender == paymentChannelAddress || 
            msg.sender == paymentChannelAddress) {
            return super.transferFrom(sender, recipient, amount);
        }
        
        // 计算手续费
        uint256 fee = (amount * feeRate) / FEE_DENOMINATOR;
        uint256 netAmount = amount - fee;
        
        // 转账
        bool success = super.transferFrom(sender, recipient, netAmount);
        
        // 收取手续费
        if (fee > 0 && success) {
            super.transferFrom(sender, feeCollector, fee);
        }
        
        return success;
    }
    
    /**
     * @dev 覆盖approve函数以支持暂停功能，允许用户在合约未暂停时授权其他地址使用代币
     * 业务逻辑：
     * 1. 验证合约未被暂停
     * 2. 执行授权操作，允许指定地址使用指定数量的代币
     * 3. 返回授权成功标志
     */
    function approve(address spender, uint256 amount) public override whenNotPaused returns (bool) {
        return super.approve(spender, amount);
    }
    
    /**
     * @dev 增加授权额度，允许用户在合约未暂停时增加其他地址的授权额度
     * 业务逻辑：
     * 1. 验证合约未被暂停
     * 2. 获取当前授权额度
     * 3. 计算新的授权额度（当前额度加上增加值）
     * 4. 更新授权额度为新值
     * 5. 返回操作成功标志
     */
    function increaseAllowance(address spender, uint256 addedValue) public whenNotPaused returns (bool) {
        _approve(_msgSender(), spender, allowance(_msgSender(), spender) + addedValue);
        return true;
    }

    /**
     * @dev 减少授权额度，允许用户在合约未暂停时减少其他地址的授权额度
     * 业务逻辑：
     * 1. 验证合约未被暂停
     * 2. 获取当前授权额度
     * 3. 验证当前授权额度大于等于要减少的值，以避免授权额度变为负数
     * 4. 计算新的授权额度（当前额度减去减少值）
     * 5. 更新授权额度为新值
     * 6. 返回操作成功标志
     */
    function decreaseAllowance(address spender, uint256 subtractedValue) public whenNotPaused returns (bool) {
        uint256 currentAllowance = allowance(_msgSender(), spender);
        require(currentAllowance >= subtractedValue, "ERC20: decreased allowance below zero");
        _approve(_msgSender(), spender, currentAllowance - subtractedValue);
        return true;
    }
    
    /**
     * @dev 接收ETH，允许合约接收ETH转账
     * 业务逻辑：
     * 1. 接收任何发送到合约的ETH，不执行额外逻辑
     */
    receive() external payable {}
} 