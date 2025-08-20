// SPDX-License-Identifier: MIT
// 许可证声明：代码采用 MIT 开源许可协议
pragma solidity ^0.8.0;
// 使用 Solidity 编译器版本为 0.8.0 或更高

// 引入 OpenZeppelin 提供的 ERC20 接口
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
// 引入 ERC721 NFT 标准合约实现
import "@openzeppelin/contracts/token/ERC721/ERC721.sol";
// 引入权限控制模块，提供 onlyOwner 修饰符
import "@openzeppelin/contracts/access/Ownable.sol";
// 引入防重入攻击的保护机制
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";

// 合约 ERC20ToNFTWrapper 继承 ERC721、Ownable 和 ReentrancyGuard
contract ERC20ToNFTWrapper is ERC721, Ownable, ReentrancyGuard {
    // 存储被包装的 ERC20 代币的合约地址（不可变）
    IERC20 public immutable wrappedToken;
    
    // NFT 的 ID 自动增长计数器，从 1 开始
    uint256 private _nextTokenId = 1;
    
    // 映射：tokenId => 包含的 ERC20 代币数量
    mapping(uint256 => uint256) public tokenAmounts;
    
    // 记录所有 NFT 中被包装的代币总量
    uint256 public totalWrappedAmount;
    
    // 包装事件（用户、NFT ID、数量）
    event TokensWrapped(address indexed user, uint256 indexed tokenId, uint256 amount);
    // 解包事件（用户、NFT ID、数量）
    event TokensUnwrapped(address indexed user, uint256 indexed tokenId, uint256 amount);
    
    // 构造函数：初始化 ERC20 合约地址、NFT 名称和符号
    constructor(
        address _wrappedToken,      // 要包装的 ERC20 合约地址
        string memory _name,        // NFT 名称
        string memory _symbol       // NFT 符号
    ) ERC721(_name, _symbol) {
        wrappedToken = IERC20(_wrappedToken); // 绑定 ERC20 合约
    }
    
    /**
     * @dev 包装函数：用户调用该方法，将代币转入合约并生成一个 NFT。
     * @param amount 用户想要包装的 ERC20 代币数量
     */
    function wrapTokens(uint256 amount) external nonReentrant {
        require(amount > 0, "Amount must be greater than 0"); // 包装数量必须大于 0
        
        // 将用户的 ERC20 代币转入合约
        require(
            wrappedToken.transferFrom(msg.sender, address(this), amount),
            "Transfer failed" // 如果失败就 revert
        );
        
        // 获取当前的 tokenId 并递增
        uint256 tokenId = _nextTokenId++;
        // 铸造一个新的 NFT 给调用者
        _mint(msg.sender, tokenId);
        
        // 记录该 NFT 包装的代币数量
        tokenAmounts[tokenId] = amount;
        // 累加总包装数量
        totalWrappedAmount += amount;
        
        // 触发包装事件
        emit TokensWrapped(msg.sender, tokenId, amount);
    }
    
    /**
     * @dev 解包函数：用户调用该方法销毁 NFT 并赎回 ERC20 代币
     * @param tokenId 用户持有的 NFT ID
     */
    function unwrapTokens(uint256 tokenId) external nonReentrant {
        require(ownerOf(tokenId) == msg.sender, "Not token owner"); // 必须是 NFT 拥有者
        
        uint256 amount = tokenAmounts[tokenId]; // 获取该 NFT 包含的代币数量
        require(amount > 0, "Invalid token");   // 必须有效
        
        _burn(tokenId);                         // 销毁 NFT
        delete tokenAmounts[tokenId];           // 删除映射中的记录
        totalWrappedAmount -= amount;           // 更新总包装数量
        
        // 将代币发送回用户
        require(
            wrappedToken.transfer(msg.sender, amount),
            "Transfer failed"
        );
        
        // 触发解包事件
        emit TokensUnwrapped(msg.sender, tokenId, amount);
    }
    
    /**
     * @dev 查询某个 NFT 对应的代币数量
     */
    function getTokenAmount(uint256 tokenId) external view returns (uint256) {
        require(_exists(tokenId), "Token does not exist"); // NFT 必须存在
        return tokenAmounts[tokenId];                      // 返回包装数量
    }
    
    /**
     * @dev 重写 tokenURI 返回 NFT 的元数据，包含描述和代币数量
     */
    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        require(_exists(tokenId), "Token does not exist"); // 确保 NFT 存在
        
        // 返回 base64 编码的 JSON 元数据（此处仅为结构示例）
        return string(abi.encodePacked(
            "data:application/json;base64,",
            _base64encode(bytes(abi.encodePacked(
                '{"name":"Wrapped Token #', _toString(tokenId), '",',
                '"description":"Contains ', _toString(tokenAmounts[tokenId]), ' tokens",',
                '"attributes":[{"trait_type":"Amount","value":', _toString(tokenAmounts[tokenId]), '}]}'
            )))
        ));
    }
    
    /**
     * @dev 辅助函数：将 uint 转换为字符串（纯 Solidity 实现）
     */
    function _toString(uint256 value) internal pure returns (string memory) {
        if (value == 0) return "0"; // 0 特判
        uint256 temp = value;
        uint256 digits;
        // 计算数字的位数
        while (temp != 0) {
            digits++;
            temp /= 10;
        }
        // 创建字节数组存储数字字符
        bytes memory buffer = new bytes(digits);
        while (value != 0) {
            digits -= 1;
            buffer[digits] = bytes1(uint8(48 + uint256(value % 10))); // 转换为 ASCII 字符
            value /= 10;
        }
        return string(buffer); // 返回字符串
    }
    
    /**
     * @dev 简化版 base64 编码函数（实际项目应使用专业库）
     */
    function _base64encode(bytes memory data) internal pure returns (string memory) {
        // 实际未实现，作为占位符
        return "placeholder";
    }
}
