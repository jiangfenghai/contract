// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

import {FundMe}  from  "./FundMe.sol";

contract FundTokenERC20 is ERC20 {

//FundMe
//1.  让FundMe的参与者，基于 mapping 来领取相应数量的通证
//2.  让FundeMe的参与者，transfer 通证
//3.  在使用完成后，需要burn 通证

 FundMe fundMe;

constructor (address fundMeAddr) ERC20("FundToken","FD"){
      fundMe = FundMe(fundMeAddr);
}

 function minit(uint256 amount) external  {
    require(fundMe.fundsToAmount(msg.sender) > amount ,"you are engory fundAmount");
    _mint(msg.sender,amount);
 }
}
