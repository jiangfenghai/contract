// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

contract Marketplace {
    // 定义Product结构体，表示一个商品
    struct Product {
        uint id; // 商品ID
        address payable seller; // 卖家地址
        string name; // 商品名称
        string description; // 商品描述
        uint price; // 单位是ether
        uint quantity; // 商品数量
        string ipfsHash; // 商品图片的IPFS哈希
        uint timestamp; // 商品发布的时间戳
        bool isSold; // 商品是否已售出
    }

    // 定义User结构体，表示一个用户
    struct User {
        address userAddress; // 用户地址
        string username; // 用户名
        bytes32 passwordHash; // 密码哈希值
        string email; // 邮箱
        bool isRegistered; // 是否注册
        uint[] favoriteProducts; // 用户收藏的商品ID
        uint[] reportedProducts; // 用户举报的商品ID
    }

    // 定义Transaction结构体，表示一次商品交易
    struct Transaction {
        uint productId; // 商品ID
        address buyer; // 买家地址
        uint quantity; // 购买数量
        uint timestamp; // 交易时间
    }

    mapping(uint => Product) public products;
    mapping(address => User) public users;
    mapping(uint => Transaction[]) public productTransactions; // 记录每个商品的交易历史
    uint public productCount; // 商品计数器

    event ProductCreated(
        uint id,
        address indexed seller,
        string name,
        string description,
        uint price,
        uint quantity,
        string ipfsHash,
        uint timestamp,
        bool isSold
    );

    event ProductPurchased(
        uint id,
        address indexed buyer,
        uint price,
        uint quantity
    );

    event ProductRemoved(uint id);

    event UserRegistered(address indexed userAddress, string username, string email);

    event UserLoggedIn(address indexed userAddress, string username);

    event ProductFavorited(address indexed user, uint productId);

    event ProductReported(address indexed user, uint productId);

    function registerUser(string memory username, string memory password, string memory email) public {
        require(!users[msg.sender].isRegistered, "User already registered");

        bytes32 passwordHash = keccak256(abi.encodePacked(password));

        users[msg.sender] = User({
            userAddress: msg.sender,
            username: username,
            passwordHash: passwordHash,
            email: email,
            isRegistered: true,
            favoriteProducts: new uint[](0) ,
            reportedProducts: new uint[](0) 
        });

        emit UserRegistered(msg.sender, username, email);
    }

    function loginUser(string memory username, string memory password, string memory email) public {
        User storage user = users[msg.sender];
        require(user.isRegistered, "User not registered");
        require(keccak256(abi.encodePacked(user.username)) == keccak256(abi.encodePacked(username)), "Invalid username");
        require(keccak256(abi.encodePacked(user.email)) == keccak256(abi.encodePacked(email)), "Invalid email");
        bytes32 hashedPassword = keccak256(abi.encodePacked(password));
        require(user.passwordHash == hashedPassword, "Invalid password");

        emit UserLoggedIn(msg.sender, user.username);
    }

    function createProduct(string memory name, string memory description, uint price, uint quantity, string memory ipfsHash) public {
        require(bytes(name).length > 0, "Name is required");
        require(price > 0, "Price must be greater than zero");
        require(quantity > 0, "Quantity must be greater than zero");

        productCount++;
        products[productCount] = Product({
            id: productCount,
            seller: payable(msg.sender),
            name: name,
            description: description,
            price: price,
            quantity: quantity,
            ipfsHash: ipfsHash,
            timestamp: block.timestamp,
            isSold: false
        });

        emit ProductCreated(productCount, msg.sender, name, description, price, quantity, ipfsHash, block.timestamp, false);
    }

    function purchaseProduct(uint id, uint quantity) public payable {
        Product storage product = products[id];
        require(product.id > 0 && product.id <= productCount, "Product does not exist");
        require(msg.value >= product.price * quantity, "Not enough Ether");
        require(!product.isSold, "Product is already sold");
        require(quantity <= product.quantity, "Not enough quantity available");

        product.seller.transfer(msg.value);
        product.quantity -= quantity;
        if (product.quantity == 0) {
            product.isSold = true;
        }

        productTransactions[id].push(Transaction({
            productId: id,
            buyer: msg.sender,
            quantity: quantity,
            timestamp: block.timestamp
        }));

        emit ProductPurchased(id, msg.sender, product.price, quantity);
    }

    function removeProduct(uint id) public {
        Product storage product = products[id];
        require(product.id > 0 && product.id <= productCount, "Product does not exist");
        require(msg.sender == product.seller, "Only seller can remove product");
        require(!product.isSold, "Product is already sold");

        product.isSold = true;

        emit ProductRemoved(id);
    }

    function favoriteProduct(uint productId) public {
        require(products[productId].id > 0, "Product does not exist");
        User storage user = users[msg.sender];
        user.favoriteProducts.push(productId);
        emit ProductFavorited(msg.sender, productId);
    }

    function reportProduct(uint productId) public {
        require(products[productId].id > 0, "Product does not exist");
        User storage user = users[msg.sender];
        user.reportedProducts.push(productId);
        emit ProductReported(msg.sender, productId);
    }

    function getFavoriteProducts(address userAddress) public view returns (uint[] memory) {
        return users[userAddress].favoriteProducts;
    }

    function getReportedProducts(address userAddress) public view returns (uint[] memory) {
        return users[userAddress].reportedProducts;
    }

    function getProducts() public view returns (Product[] memory) {
        uint itemCount = 0;
        for (uint i = 1; i <= productCount; i++) {
            if (products[i].id != 0) {
                itemCount++;
            }
        }

        Product[] memory result = new Product[](itemCount);
        uint counter = 0;
        for (uint i = 1; i <= productCount; i++) {
            if (products[i].id != 0) {
                result[counter] = products[i];
                counter++;
            }
        }
        return result;
    }

    function getProduct(uint id) public view returns (Product memory) {
        require(products[id].id > 0 && products[id].id <= productCount, "Product does not exist");
        return products[id];
    }

    function getProductTransactions(uint id) public view returns (Transaction[] memory) {
        require(products[id].id > 0 && products[id].id <= productCount, "Product does not exist");
        return productTransactions[id];
    }
}
