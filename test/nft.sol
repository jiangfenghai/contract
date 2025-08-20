// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

contract StorageCardNFT is ERC721, Ownable {
    using SafeERC20 for IERC20;

    // 映射：将 NFT 的 tokenId 映射到它存储的代币数量
    mapping(uint256 => uint256) public tokenStored;

    // 存储代币的合约地址
    IERC20 public token;
    //public uint256  tokeId;
    event Deposited(address indexed from, uint256 indexed tokenId, uint256 amount);
    event Withdrawn(address indexed to, uint256 indexed tokenId, uint256 amount);

    constructor(address _tokenAddress) ERC721("StorageCardNFT", "SCN") Ownable(msg.sender) {
        token = IERC20(_tokenAddress);
    }

    // 铸造一个新的 NFT，只能由合约所有者调用
    function mint(address to,uint256 tokenId) public onlyOwner {
        _safeMint(to, tokenId);
    }

    /**
     * @dev 存入代币到指定的 NFT 中
     * @param tokenId 想要存入代币的 NFT 的 ID
     * @param amount 存入的代币数量
     */
    function deposit(uint256 tokenId, uint256 amount) public {
        // 确保调用者是 NFT 的所有者
        require(ownerOf(tokenId) == msg.sender, "Caller must own the NFT");
        // 确保存入的数量大于0
        require(amount > 0, "Amount must be greater than zero");
        
        // 使用 SafeERC20 库从调用者地址转移代币到本合约
        token.safeTransferFrom(msg.sender, address(this), amount);
        
        // 更新 NFT 内部的代币存储数量
        tokenStored[tokenId] += amount;
        
        emit Deposited(msg.sender, tokenId, amount);
    }

    /**
     * @dev 从指定的 NFT 中取出代币
     * @param tokenId 想要取出代币的 NFT 的 ID
     *
     */
   function withdraw(uint256 tokenId) public {
    // 确保调用者是 NFT 的所有者
    require(ownerOf(tokenId) == msg.sender, "Caller must own the NFT");
    token.safeTransfer(msg.sender, tokenStored[tokenId]);
    tokenStored[tokenId] = 0;
}
     /**
     * @dev 销毁一个 NFT
     * 只有 NFT 的所有者或被授权的地址可以调用
     * 在销毁前，必须确保 NFT 中存储的代币已被全部取出
     * @param tokenId 需要被销毁的 NFT 的 ID
     */
    function burn(uint256 tokenId) public {
        // 确保调用者是 NFT 的所有者或被授权者
           require(ownerOf(tokenId) == msg.sender, "Caller must own the NFT");
        // 关键检查：确保 NFT 内部没有存储任何代币
        require(tokenStored[tokenId] == 0, "StorageCardNFT: Cannot burn NFT with stored tokens, please withdraw first.");
        // 调用父合约的 _burn 函数来销毁 NFT
        _burn(tokenId);
    }
}