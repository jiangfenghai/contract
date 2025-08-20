// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "@openzeppelin/contracts/utils/structs/EnumerableSet.sol";
import "./CoffeeToken.sol";

/**
 * @title CoffeeShopRegistry
 * @dev 咖啡店注册表合约，用于管理咖啡店信息和注册
 */
contract CoffeeShopRegistry is AccessControl, Pausable {
    using EnumerableSet for EnumerableSet.AddressSet;
    
    // Roles
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant MANAGER_ROLE = keccak256("MANAGER_ROLE");
    bytes32 public constant PAYMENT_CONTRACT_ROLE = keccak256("PAYMENT_CONTRACT_ROLE");
    
    // 咖啡店结构
    struct Shop {
        string name;                  // 店铺名称
        string metadata;              // 元数据（JSON字符串，可包含地址、描述、图片URL等）
        address owner;                // 店铺所有者
        uint256 registeredAt;         // 注册时间
        uint256 transactionCount;     // 交易次数
        bool isActive;                // 是否活跃
        uint256 reputation;           // 信誉评分（1-100）
    }
    
    // 优化：定义ShopInfo结构体，包含Shop和expiresAt
    struct ShopInfo {
        string name;
        string metadata;
        address owner;
        uint256 registeredAt;
        uint256 transactionCount;
        bool isActive;
        uint256 reputation;
        uint256 expiresAt;
    }
    
    // 咖啡代币合约引用
    CoffeeToken public coffeeToken;
    
    // 注册费用
    uint256 public registrationFee = 100 * 10**18;  // 100 tokens
    uint256 public renewalFee = 50 * 10**18;       // 50 tokens
    
    // 注册期限
    uint256 public registrationPeriod = 365 days;  // 默认注册1年
    
    // 店铺mapping
    mapping(address => Shop) public shops;
    
    // 存储所有活跃的店铺地址
    EnumerableSet.AddressSet private activeShops;
    
    // 店铺订阅过期时间
    mapping(address => uint256) public shopExpirations;
    
    // 店铺的管理员地址
    mapping(address => EnumerableSet.AddressSet) private shopManagers;
    
    // 事件
    event ShopRegistered(
        address indexed shopAddress,
        string name,
        address indexed owner,
        uint256 expiresAt
    );
    
    event ShopRenewed(
        address indexed shopAddress,
        uint256 newExpiresAt
    );
    
    event ShopUpdated(
        address indexed shopAddress,
        string name,
        string metadata
    );
    
    event ShopDeactivated(
        address indexed shopAddress,
        string reason
    );
    
    event ShopReactivated(
        address indexed shopAddress
    );
    
    event ShopManagerAdded(
        address indexed shopAddress,
        address indexed manager
    );
    
    event ShopManagerRemoved(
        address indexed shopAddress,
        address indexed manager
    );
    
    event FeeUpdated(
        string feeType,
        uint256 newFee
    );
    
    event TransactionRecorded(
        address indexed shopAddress,
        uint256 newCount
    );
    
    event ReputationUpdated(
        address indexed shopAddress,
        uint256 newReputation
    );
    
    /**
     * @dev 构造函数，初始化咖啡店注册表合约
     * @param _coffeeToken 咖啡代币合约地址
     * 业务逻辑：
     * 1. 验证传入的咖啡代币合约地址有效（不为零地址）
     * 2. 设置咖啡代币合约引用，以便后续进行代币操作
     * 3. 为合约部署者分配默认管理员角色、管理员角色和经理角色
     * 4. 将合约初始化为暂停状态，防止在设置完成前被使用
     */
    constructor(address _coffeeToken) {
        require(_coffeeToken != address(0), "Invalid token address");
        
        coffeeToken = CoffeeToken(payable(_coffeeToken));
        
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(ADMIN_ROLE, msg.sender);
        _grantRole(MANAGER_ROLE, msg.sender);
        
        _pause(); // 默认暂停状态
    }
    
    /**
     * @dev 注册新咖啡店，允许用户为特定地址注册咖啡店信息
     * @param shopAddress 店铺地址
     * @param name 店铺名称
     * @param metadata 店铺元数据
     * 业务逻辑：
     * 1. 验证合约未被暂停
     * 2. 验证店铺地址有效（不为零地址）
     * 3. 验证店铺名称不为空
     * 4. 验证该店铺地址未被注册过
     * 5. 从调用者地址收取注册费用，转移到合约地址
     * 6. 创建新的店铺记录，包含名称、元数据、所有者地址、注册时间、初始交易次数、活跃状态和初始信誉值
     * 7. 设置店铺的注册过期时间为当前时间加上注册期限
     * 8. 将店铺地址添加到活跃店铺集合中
     * 9. 触发ShopRegistered事件，记录店铺注册信息和过期时间
     */
    function registerShop(address shopAddress, string memory name, string memory metadata) 
        external 
        whenNotPaused
    {
        require(shopAddress != address(0), "Invalid shop address");
        require(bytes(name).length > 0, "Name cannot be empty");
        require(shops[shopAddress].registeredAt == 0, "Shop already registered");
        
        // 收取注册费
        require(coffeeToken.transferFrom(msg.sender, address(this), registrationFee), 
                "Registration fee transfer failed");
        
        // 创建店铺
        shops[shopAddress] = Shop({
            name: name,
            metadata: metadata,
            owner: msg.sender,
            registeredAt: block.timestamp,
            transactionCount: 0,
            isActive: true,
            reputation: 50 // 初始信誉值 (1-100)
        });
        
        // 设置过期时间
        shopExpirations[shopAddress] = block.timestamp + registrationPeriod;
        
        // 添加到活跃店铺集合
        activeShops.add(shopAddress);
        
        emit ShopRegistered(shopAddress, name, msg.sender, shopExpirations[shopAddress]);
    }
    
    /**
     * @dev 更新店铺信息，允许授权用户更新咖啡店的名称和元数据
     * @param shopAddress 店铺地址
     * @param name 新店铺名称
     * @param metadata 新店铺元数据
     * 业务逻辑：
     * 1. 验证调用者有权限操作该店铺（店铺所有者、店铺管理员或系统管理员）
     * 2. 验证店铺已注册
     * 3. 验证店铺当前处于活跃状态
     * 4. 验证新店铺名称不为空
     * 5. 更新店铺的名称和元数据
     * 6. 触发ShopUpdated事件，记录店铺更新信息
     */
    function updateShop(address shopAddress, string memory name, string memory metadata) 
        external
    {
        require(_isAuthorized(shopAddress), "Not authorized");
        require(shops[shopAddress].registeredAt > 0, "Shop not registered");
        require(shops[shopAddress].isActive, "Shop not active");
        require(bytes(name).length > 0, "Name cannot be empty");
        
        shops[shopAddress].name = name;
        shops[shopAddress].metadata = metadata;
        
        emit ShopUpdated(shopAddress, name, metadata);
    }
    
    /**
     * @dev 续订店铺注册，允许授权用户延长店铺注册有效期
     * @param shopAddress 店铺地址
     * @param extensionPeriod 延长时间（秒）
     * 业务逻辑：
     * 1. 验证调用者有权限操作该店铺（店铺所有者、店铺管理员或系统管理员）
     * 2. 验证店铺已注册
     * 3. 验证延长时间有效（大于0且不超过5年）
     * 4. 根据延长时间比例计算续订费用
     * 5. 从调用者地址收取续订费用，转移到合约地址
     * 6. 更新店铺的过期时间，增加延长时间
     * 7. 如果店铺之前处于非活跃状态，则重新激活店铺并添加到活跃店铺集合
     * 8. 触发ShopReactivated事件（如果重新激活）
     * 9. 触发ShopRenewed事件，记录店铺续订信息和新过期时间
     */
    function renewShop(address shopAddress, uint256 extensionPeriod) 
        external
    {
        require(_isAuthorized(shopAddress), "Not authorized");
        require(shops[shopAddress].registeredAt > 0, "Shop not registered");
        require(extensionPeriod > 0 && extensionPeriod <= 5 * 365 days, "Invalid extension period");
        
        // 计算费用（按比例）
        uint256 fee = (renewalFee * extensionPeriod) / registrationPeriod;
        
        // 收取续订费
        require(coffeeToken.transferFrom(msg.sender, address(this), fee), 
                "Renewal fee transfer failed");
        
        // 更新过期时间
        shopExpirations[shopAddress] += extensionPeriod;
        
        // 如果店铺之前不活跃，重新激活
        if (!shops[shopAddress].isActive) {
            shops[shopAddress].isActive = true;
            activeShops.add(shopAddress);
            
            emit ShopReactivated(shopAddress);
        }
        
        emit ShopRenewed(shopAddress, shopExpirations[shopAddress]);
    }
    
    /**
     * @dev 停用店铺，允许授权用户或管理员停用咖啡店
     * @param shopAddress 店铺地址
     * @param reason 停用原因
     * 业务逻辑：
     * 1. 验证调用者有权限操作该店铺（店铺所有者、店铺管理员或系统管理员）
     * 2. 验证店铺已注册
     * 3. 验证店铺当前处于活跃状态
     * 4. 将店铺标记为非活跃状态
     * 5. 从活跃店铺集合中移除店铺地址
     * 6. 触发ShopDeactivated事件，记录店铺停用信息和原因
     */
    function deactivateShop(address shopAddress, string memory reason) 
        external
    {
        require(
            _isAuthorized(shopAddress) || hasRole(ADMIN_ROLE, msg.sender),
            "Not authorized"
        );
        require(shops[shopAddress].registeredAt > 0, "Shop not registered");
        require(shops[shopAddress].isActive, "Shop already inactive");
        
        shops[shopAddress].isActive = false;
        activeShops.remove(shopAddress);
        
        emit ShopDeactivated(shopAddress, reason);
    }
    
    /**
     * @dev 添加店铺管理员，允许店铺所有者添加管理员
     * @param shopAddress 店铺地址
     * @param manager 管理员地址
     * 业务逻辑：
     * 1. 验证调用者是店铺所有者
     * 2. 验证管理员地址有效（不为零地址）
     * 3. 验证该地址尚未是店铺管理员
     * 4. 将地址添加到店铺管理员集合中
     * 5. 触发ShopManagerAdded事件，记录添加管理员信息
     */
    function addShopManager(address shopAddress, address manager) 
        external
    {
        require(shops[shopAddress].owner == msg.sender, "Not shop owner");
        require(manager != address(0), "Invalid manager address");
        require(!shopManagers[shopAddress].contains(manager), "Already a manager");
        
        shopManagers[shopAddress].add(manager);
        
        emit ShopManagerAdded(shopAddress, manager);
    }
    
    /**
     * @dev 移除店铺管理员，允许店铺所有者移除管理员
     * @param shopAddress 店铺地址
     * @param manager 管理员地址
     * 业务逻辑：
     * 1. 验证调用者是店铺所有者
     * 2. 验证该地址是店铺管理员
     * 3. 从店铺管理员集合中移除该地址
     * 4. 触发ShopManagerRemoved事件，记录移除管理员信息
     */
    function removeShopManager(address shopAddress, address manager) 
        external
    {
        require(shops[shopAddress].owner == msg.sender, "Not shop owner");
        require(shopManagers[shopAddress].contains(manager), "Not a manager");
        
        shopManagers[shopAddress].remove(manager);
        
        emit ShopManagerRemoved(shopAddress, manager);
    }
    
    /**
     * @dev 记录交易，允许支付合约角色记录店铺交易次数
     * @param shopAddress 店铺地址
     * 业务逻辑：
     * 1. 验证调用者具有支付合约角色
     * 2. 验证店铺已注册
     * 3. 增加店铺的交易次数计数
     * 4. 触发TransactionRecorded事件，记录交易次数更新信息
     */
    function incrementTransactionCount(address shopAddress) 
        external 
        onlyRole(PAYMENT_CONTRACT_ROLE)
    {
        require(shops[shopAddress].registeredAt > 0, "Shop not registered");
        
        shops[shopAddress].transactionCount++;
        
        emit TransactionRecorded(shopAddress, shops[shopAddress].transactionCount);
    }
    
    /**
     * @dev 设置店铺信誉评分，允许管理员角色设置店铺信誉评分
     * @param shopAddress 店铺地址
     * @param reputation 新信誉评分（1-100）
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 验证店铺已注册
     * 3. 验证新信誉评分在有效范围内（1-100）
     * 4. 更新店铺的信誉评分
     * 5. 触发ReputationUpdated事件，记录信誉评分更新信息
     */
    function setShopReputation(address shopAddress, uint256 reputation) 
        external 
        onlyRole(ADMIN_ROLE)
    {
        require(shops[shopAddress].registeredAt > 0, "Shop not registered");
        require(reputation >= 1 && reputation <= 100, "Invalid reputation score");
        
        shops[shopAddress].reputation = reputation;
        
        emit ReputationUpdated(shopAddress, reputation);
    }
    
    /**
     * @dev 设置注册费，允许管理员角色更新注册费用
     * @param newFee 新注册费
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 更新注册费用为新值
     * 3. 触发FeeUpdated事件，记录注册费用更新信息
     */
    function setRegistrationFee(uint256 newFee) 
        external 
        onlyRole(ADMIN_ROLE)
    {
        registrationFee = newFee;
        emit FeeUpdated("registrationFee", newFee);
    }
    
    /**
     * @dev 设置续订费，允许管理员角色更新续订费用
     * @param newFee 新续订费
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 更新续订费用为新值
     * 3. 触发FeeUpdated事件，记录续订费用更新信息
     */
    function setRenewalFee(uint256 newFee) 
        external 
        onlyRole(ADMIN_ROLE)
    {
        renewalFee = newFee;
        emit FeeUpdated("renewalFee", newFee);
    }
    
    /**
     * @dev 设置注册期限，允许管理员角色更新注册期限
     * @param newPeriod 新注册期限（秒）
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 验证新注册期限不少于30天
     * 3. 更新注册期限为新值
     * 4. 触发FeeUpdated事件，记录注册期限更新信息
     */
    function setRegistrationPeriod(uint256 newPeriod) 
        external 
        onlyRole(ADMIN_ROLE)
    {
        require(newPeriod >= 30 days, "Period too short");
        registrationPeriod = newPeriod;
        emit FeeUpdated("registrationPeriod", newPeriod);
    }
    
    /**
     * @dev 授权支付合约，允许管理员角色授权支付合约角色
     * @param paymentContract 支付合约地址
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 为指定地址授予支付合约角色
     */
    function authorizePaymentContract(address paymentContract) 
        external 
        onlyRole(ADMIN_ROLE)
    {
        grantRole(PAYMENT_CONTRACT_ROLE, paymentContract);
    }
    
    /**
     * @dev 撤销支付合约授权，允许管理员角色撤销支付合约角色授权
     * @param paymentContract 支付合约地址
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 撤销指定地址的支付合约角色
     */
    function revokePaymentContract(address paymentContract) 
        external 
        onlyRole(ADMIN_ROLE)
    {
        revokeRole(PAYMENT_CONTRACT_ROLE, paymentContract);
    }
    
    /**
     * @dev 提取代币，允许管理员角色提取合约中的代币
     * @param amount 提取数量
     * @param recipient 接收者地址
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 验证接收者地址有效（不为零地址）
     * 3. 执行代币转账，将指定数量的代币从合约地址转到接收者地址
     */
    function withdrawTokens(uint256 amount, address recipient) 
        external 
        onlyRole(ADMIN_ROLE)
    {
        require(recipient != address(0), "Invalid recipient");
        
        require(coffeeToken.transfer(recipient, amount), "Transfer failed");
    }
    
    /**
     * @dev 暂停合约，允许管理员角色暂停合约功能
     * 业务逻辑：
     * 1. 验证调用者具有管理员角色
     * 2. 调用内部函数暂停合约，禁用某些功能如注册和更新店铺信息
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
     * @dev 检查店铺是否活跃，允许任何人查看店铺是否处于活跃状态
     * @param shopAddress 店铺地址
     * @return 是否活跃
     * 业务逻辑：
     * 1. 检查店铺是否已注册、是否处于活跃状态以及注册是否未过期
     * 2. 返回店铺的活跃状态结果
     */
    function isActiveShop(address shopAddress) 
        external 
        view 
        returns (bool)
    {
        // 检查注册状态、活跃状态和是否过期
        return shops[shopAddress].isActive && 
               shops[shopAddress].registeredAt > 0 && 
               shopExpirations[shopAddress] > block.timestamp;
    }
    
    /**
     * @dev 获取店铺信息，允许任何人获取特定店铺的详细信息
     * @param shopAddress 店铺地址
     * @return info 店铺信息结构体
     * 业务逻辑：
     * 1. 从存储中获取指定店铺地址的店铺信息
     * 2. 构建包含店铺信息和过期时间的结构体
     * 3. 返回店铺信息结构体
     */
    function getShopInfo(address shopAddress)
        external
        view
        returns (ShopInfo memory info)
    {
        Shop storage shop = shops[shopAddress];
        info = ShopInfo({
            name: shop.name,
            metadata: shop.metadata,
            owner: shop.owner,
            registeredAt: shop.registeredAt,
            transactionCount: shop.transactionCount,
            isActive: shop.isActive,
            reputation: shop.reputation,
            expiresAt: shopExpirations[shopAddress]
        });
    }
    
    /**
     * @dev 获取活跃店铺数量，允许任何人获取当前活跃店铺的数量
     * @return 活跃店铺数量
     * 业务逻辑：
     * 1. 返回活跃店铺集合的当前长度
     */
    function getActiveShopCount() 
        external 
        view 
        returns (uint256)
    {
        return activeShops.length();
    }
    
    /**
     * @dev 获取活跃店铺地址（分页），允许任何人获取活跃店铺地址的分页列表
     * @param startIndex 起始索引
     * @param count 数量
     * @return 店铺地址数组
     * 业务逻辑：
     * 1. 计算分页结束索引，确保不超过活跃店铺集合长度
     * 2. 计算结果数组长度
     * 3. 创建结果数组，遍历活跃店铺集合，从起始索引开始获取指定数量的地址
     * 4. 返回活跃店铺地址数组
     */
    function getActiveShops(uint256 startIndex, uint256 count) 
        external 
        view 
        returns (address[] memory)
    {
        uint256 endIndex = _min(startIndex + count, activeShops.length());
        uint256 resultLength = endIndex - startIndex;
        
        address[] memory result = new address[](resultLength);
        for (uint256 i = 0; i < resultLength; i++) {
            result[i] = activeShops.at(startIndex + i);
        }
        
        return result;
    }
    
    /**
     * @dev 检查地址是否为店铺管理员，允许任何人检查特定地址是否为店铺管理员
     * @param shopAddress 店铺地址
     * @param manager 管理员地址
     * @return 是否是管理员
     * 业务逻辑：
     * 1. 检查指定店铺的管理员集合是否包含指定地址
     * 2. 返回检查结果
     */
    function isShopManager(address shopAddress, address manager) 
        external 
        view 
        returns (bool)
    {
        return shopManagers[shopAddress].contains(manager);
    }
    
    /**
     * @dev 获取店铺管理员数量，允许任何人获取特定店铺的管理员数量
     * @param shopAddress 店铺地址
     * @return 管理员数量
     * 业务逻辑：
     * 1. 返回指定店铺管理员集合的当前长度
     */
    function getShopManagerCount(address shopAddress) 
        external 
        view 
        returns (uint256)
    {
        return shopManagers[shopAddress].length();
    }
    
    /**
     * @dev 获取店铺管理员地址（分页），允许任何人获取特定店铺管理员地址的分页列表
     * @param shopAddress 店铺地址
     * @param startIndex 起始索引
     * @param count 数量
     * @return 管理员地址数组
     * 业务逻辑：
     * 1. 计算分页结束索引，确保不超过店铺管理员集合长度
     * 2. 计算结果数组长度
     * 3. 创建结果数组，遍历店铺管理员集合，从起始索引开始获取指定数量的地址
     * 4. 返回店铺管理员地址数组
     */
    function getShopManagers(address shopAddress, uint256 startIndex, uint256 count) 
        external 
        view 
        returns (address[] memory)
    {
        uint256 endIndex = _min(startIndex + count, shopManagers[shopAddress].length());
        uint256 resultLength = endIndex - startIndex;
        
        address[] memory result = new address[](resultLength);
        for (uint256 i = 0; i < resultLength; i++) {
            result[i] = shopManagers[shopAddress].at(startIndex + i);
        }
        
        return result;
    }
    
    /**
     * @dev 内部函数：检查是否有权限操作店铺，检查调用者是否具有操作特定店铺的权限
     * @param shopAddress 店铺地址
     * @return 是否有权限
     * 业务逻辑：
     * 1. 检查调用者是否为店铺所有者
     * 2. 检查调用者是否为店铺管理员
     * 3. 检查调用者是否具有系统管理员角色
     * 4. 返回权限检查结果
     */
    function _isAuthorized(address shopAddress) internal view returns (bool) {
        return shops[shopAddress].owner == msg.sender || 
               shopManagers[shopAddress].contains(msg.sender) || 
               hasRole(ADMIN_ROLE, msg.sender);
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