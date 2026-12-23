// main
let args = [1, 2]
let l1 = args.count > 1 && args[1] == 2
if args.count > 1 && args[1] == 3 { print1(1) }
let l2 = args.count > 1 && l1
guard args.count == 2, let ms = Optional(3), args.count > 1 && ms > 1 else { fatalError() }
let l3 = args.count > 1 && ms > 1
if args.count > 1 && ms == 3 && l1 { print1(1) }
let l4 = [1].map { $0 + ms + args[0] }
let l5 = l1 && args[ms] > 1
var v1 = 3
let l6 = l1 && v1 > 1
if l1 && v1 > 2 { v1 = 2 }
while l1 && v1 > 3 { v1 = 4 }
func print1(_ x: Int) {}
