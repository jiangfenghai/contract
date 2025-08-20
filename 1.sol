// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

contract Test {
    uint private num;

    //num初始化为0
    constructor() {
        num = 0;
    }

    function add(uint count) public {
        num = num + count;
    }

    function getNum() public view returns (uint) {
        return num;
    }
}