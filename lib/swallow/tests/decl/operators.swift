infix operator +++; prefix operator +++; postfix operator +++  // ! ';' is not allowed in operator names | ';' is not allowed in operator names
protocol C6386 { func +++() -> Int }  // ! operator '+++' declared in type 'C6386' must be 'static'
struct C6491 { func =() -> Int { 0 } }  // ! expected identifier and function signature in function | unexpected code '=() -> Int' in function
struct C6383 { func +++() -> Int { 0 } }  // ! operator '+++' declared in type 'C6383' must be 'static'
extension Int { struct H6387 { }; func +++() -> Int { 0 } }  // ! operator '+++' declared in type 'Int' must be 'static'
struct C6389 { func +++(a: Self) -> Int { 0 } }  // ! operator '+++' declared in type 'C6389' must be 'static'
extension Int { struct H6403 { }; func +++(a: Int, b: Int) -> Int { 0 } }  // ! operator '+++' declared in type 'Int' must be 'static'
struct C6416 { func -(a: Self) -> Int { 0 } }  // ! operator '-' declared in type 'C6416' must be 'static'
struct C7199 { prefix func ==(a: Self) -> Int { 0 } }  // ! operator '==' declared in type 'C7199' must be 'static'
struct C7220 { prefix func &() -> Int { 0 } }  // ! 'prefix' requires a function with one argument | operator '&' declared in type 'C7220' must be 'static'
