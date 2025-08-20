// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

contract MarketToken is ERC20, Ownable {
    // 构造函数需要同时初始化两个父合约
    constructor() ERC20("Market Token", "USDT") Ownable(msg.sender) {
        // 部署时，铸造 100 万个代币给合约部署者
        _mint(msg.sender, 1_000_000 * 10 ** decimals());
    }

    // 只有合约所有者可以调用这个函数来铸造新代币
    function mint(address to, uint256 amount) external onlyOwner {
        _mint(to, amount);
    }
}