(* blackbox *) module leaf(input [2:0] a, output y); endmodule
module top(input a, input [1:0] b, output y);
  leaf u(.a({a,b[1],b[0]}), .y(y));
endmodule
