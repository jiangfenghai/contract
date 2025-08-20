// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

contract  HelloWordld{
// struct: 结构体
// array: 数组
// mapping: 映射
   struct Info{
    string phrase;
    uint256 id;
    address addr;
   }
   Info[] infos ;

   mapping(uint256 id => Info info ) infoMppping;
 //基本类型
  bool   boolVar_1 =   true ;
  bool boolVar_2  = false ; 

   uint256   unintVar  = 1;

   int256  intVar  =  -1 ;

   bytes32  byteVar = "Hello World";

   string  strVar =  "Hello World" ;

    address  addrVar  =   0x5B38Da6a701c568545dCfcB03FcB875f56beddC4;
        function  sayhello(uint256 _id)  public view  returns(string memory ){
            for(uint256 i = 0 ; i <  infos.length; i++){
                if(infos[i].id == _id){
                    addinfo(infos[i].phrase);
                }
            }
            return   addinfo(strVar) ;
        }

     function  setHelloWorld(string memory newString,uint256 id)  public     {
        strVar = newString;
        Info memory info  = Info(newString,id,msg.sender);
          infoMppping[id] =  info;
     }

       function addinfo(string memory helloWorldStr ) internal  pure  returns (string memory){
               return string.concat(helloWorldStr,"from Frank's contract ");
       }
//数据存储模式
       /*
       1.storage  永久性存储 
       2.memory   入参能进行修改
       3.calldata  无法进行修改
       4.stack
       5.codes
       6.logs
       */
}
