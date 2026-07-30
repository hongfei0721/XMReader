#import "XMXMLNode.h"
#import "XMReaderUtilities.h"

@implementation XMXMLNode
- (instancetype)init {
    self = [super init];
    if (self) {
        _name = @"";
        _attributes = @{};
        _children = [NSMutableArray array];
        _mutableText = [NSMutableString string];
    }
    return self;
}
- (NSString *)text {
    return [self.mutableText stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}
- (XMXMLNode *)firstChildNamed:(NSString *)name {
    return [self childrenNamed:name].firstObject;
}
- (NSArray<XMXMLNode *> *)childrenNamed:(NSString *)name {
    NSString *localName = name.lowercaseString;
    NSPredicate *predicate = [NSPredicate predicateWithBlock:^BOOL(XMXMLNode *node, NSDictionary *bindings) {
        return [node.name isEqualToString:localName];
    }];
    return [self.children filteredArrayUsingPredicate:predicate];
}
- (NSArray<XMXMLNode *> *)descendantsNamed:(NSString *)name {
    NSString *localName = name.lowercaseString;
    NSMutableArray<XMXMLNode *> *result = [NSMutableArray array];
    for (XMXMLNode *child in self.children) {
        if ([child.name isEqualToString:localName]) {
            [result addObject:child];
        }
        [result addObjectsFromArray:[child descendantsNamed:localName]];
    }
    return result;
}
@end

@interface XMXMLDocument () <NSXMLParserDelegate>
@property (nonatomic, strong, readwrite, nullable) XMXMLNode *root;
@property (nonatomic, strong) NSMutableArray<XMXMLNode *> *stack;
@property (nonatomic, strong, nullable) NSError *parsingError;
@property (nonatomic, assign) NSUInteger nodeCount;
@property (nonatomic, assign) NSUInteger characterCount;
@end

@implementation XMXMLDocument

static BOOL XMXMLDataContainsDeclaration(NSData *data, NSString *declaration) {
    NSArray<NSNumber *> *encodings = @[
        @(NSUTF8StringEncoding),
        @(NSUTF16LittleEndianStringEncoding),
        @(NSUTF16BigEndianStringEncoding),
        @(NSUTF32LittleEndianStringEncoding),
        @(NSUTF32BigEndianStringEncoding)
    ];
    for (NSNumber *encodingValue in encodings) {
        NSStringEncoding encoding = encodingValue.unsignedIntegerValue;
        for (NSString *variant in @[declaration.uppercaseString, declaration.lowercaseString]) {
            NSData *needle = [variant dataUsingEncoding:encoding];
            if (needle.length > 0 &&
                [data rangeOfData:needle options:0 range:NSMakeRange(0, data.length)].location !=
                    NSNotFound) {
                return YES;
            }
        }
    }
    return NO;
}

+ (BOOL)validateXMLData:(NSData *)data error:(NSError **)error {
    if (data.length == 0) {
        if (error) *error = XMReaderMakeError(XMReaderErrorInvalidDocument,
                                               @"The XML document is empty.", nil);
        return NO;
    }
    if (data.length > 32 * 1024 * 1024) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorResourceLimit, @"The XML document exceeds the 32 MB safety limit.", nil);
        return NO;
    }
    if (XMXMLDataContainsDeclaration(data, @"<!DOCTYPE") ||
        XMXMLDataContainsDeclaration(data, @"<!ENTITY")) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"DTD and entity declarations are not supported.", nil);
        return NO;
    }
    return YES;
}

+ (instancetype)documentWithData:(NSData *)data error:(NSError **)error {
    if (![self validateXMLData:data error:error]) return nil;
    XMXMLDocument *document = [[self alloc] init];
    document.stack = [NSMutableArray array];
    NSXMLParser *parser = [[NSXMLParser alloc] initWithData:data];
    parser.shouldProcessNamespaces = NO;
    parser.shouldResolveExternalEntities = NO;
    parser.delegate = document;
    if (![parser parse]) {
        if (error) {
            *error = document.parsingError ?: parser.parserError ?:
                XMReaderMakeError(XMReaderErrorInvalidDocument, @"XML parsing failed.", nil);
        }
        return nil;
    }
    if (!document.root) {
        if (error) *error = XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"The XML document has no root element.", nil);
        return nil;
    }
    return document;
}

- (void)stopParser:(NSXMLParser *)parser description:(NSString *)description {
    if (self.parsingError) return;
    self.parsingError = XMReaderMakeError(XMReaderErrorResourceLimit, description, nil);
    [parser abortParsing];
}

- (void)parser:(NSXMLParser *)parser
didStartElement:(NSString *)elementName
   namespaceURI:(NSString *)namespaceURI
  qualifiedName:(NSString *)qName
     attributes:(NSDictionary<NSString *,NSString *> *)attributeDict {
    self.nodeCount += 1;
    if (self.stack.count >= 256 || self.nodeCount > 100000 ||
        attributeDict.count > 1024) {
        [self stopParser:parser description:@"The XML document exceeds structural safety limits."];
        return;
    }
    XMXMLNode *node = [[XMXMLNode alloc] init];
    node.name = XMReaderXMLLocalName(elementName);
    NSMutableDictionary *attributes = [NSMutableDictionary dictionaryWithCapacity:attributeDict.count];
    [attributeDict enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSString *value, BOOL *stop) {
        attributes[XMReaderXMLLocalName(key)] = value;
        attributes[key.lowercaseString] = value;
        self.characterCount += key.length + value.length;
    }];
    if (self.characterCount > 16 * 1024 * 1024) {
        [self stopParser:parser description:@"The XML document contains too much text."];
        return;
    }
    node.attributes = attributes;
    XMXMLNode *parent = self.stack.lastObject;
    if (parent) {
        [parent.children addObject:node];
    } else {
        self.root = node;
    }
    [self.stack addObject:node];
}

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string {
    self.characterCount += string.length;
    if (self.characterCount > 16 * 1024 * 1024) {
        [self stopParser:parser description:@"The XML document contains too much text."];
        return;
    }
    [self.stack.lastObject.mutableText appendString:string];
}

- (void)parser:(NSXMLParser *)parser
 didEndElement:(NSString *)elementName
  namespaceURI:(NSString *)namespaceURI
 qualifiedName:(NSString *)qName {
    if (self.stack.count > 0) [self.stack removeLastObject];
}

- (void)parser:(NSXMLParser *)parser parseErrorOccurred:(NSError *)parseError {
    if (!self.parsingError) self.parsingError = parseError;
}

- (void)parser:(NSXMLParser *)parser
foundInternalEntityDeclarationWithName:(NSString *)name
         value:(NSString *)value {
    if (!self.parsingError) {
        self.parsingError = XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"XML entity declarations are not supported.", nil);
    }
    [parser abortParsing];
}

- (void)parser:(NSXMLParser *)parser
foundExternalEntityDeclarationWithName:(NSString *)name
      publicID:(NSString *)publicID
      systemID:(NSString *)systemID {
    if (!self.parsingError) {
        self.parsingError = XMReaderMakeError(
            XMReaderErrorInvalidDocument, @"External XML entities are not supported.", nil);
    }
    [parser abortParsing];
}

@end
