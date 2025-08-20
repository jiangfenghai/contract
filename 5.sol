// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

contract BalanceChecker {
    // 存储每个地址的余额
    mapping(address => uint256) public balances;

    // 构造函数，初始化合约时可以设置一些地址的余额
    constructor() {
        balances[msg.sender] = 1000; // 示例，部署合约时给部署者设置 1000 的余额
    }

    // 查询余额的函数
    function checkBalance(address user) public view returns (uint256) {
        return balances[user];
    }

    // 用于演示，可以给一个地址充值余额
    function deposit(address user, uint256 amount) public {
        balances[user] += amount;
    }
}
