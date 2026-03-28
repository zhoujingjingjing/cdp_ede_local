// 2-to-4 译码器 
// 根据 2 位宽的输入将 4 位宽输出解码为“独热码”
module decoder_2_4(
    input  wire [ 1:0] in, // 2位输入端口
    output wire [ 3:0] co  // 4位输出端口
);


genvar i;/*Generate Variable（生成变量）,
         只存在于在这个代码被编译的瞬间，
        用来帮软件数数的。一旦电路被生成完毕，这个变量就“死”了
        不要用 integer 或者 reg*/
         
generate for (i=0; i<4; i=i+1) begin : gen_for_dec_2_4//给下面的循环块生成块起的名字
    assign co[i] = (in == i);
end endgenerate

endmodule


// 4-to-16 译码器
module decoder_4_16(
    input  wire [ 3:0] in,
    output wire [15:0] co
);

genvar i;
generate for (i=0; i<16; i=i+1) begin : gen_for_dec_4_16
    assign co[i] = (in == i);
end endgenerate

endmodule


// 5-to-32 译码器
module decoder_5_32(
    input  wire [ 4:0] in,
    output wire [31:0] co
);

genvar i;
generate for (i=0; i<32; i=i+1) begin : gen_for_dec_5_32
    assign co[i] = (in == i);
end endgenerate

endmodule


// 6-to-64 译码器
module decoder_6_64(
    input  wire [ 5:0] in,
    output wire [63:0] co
);

genvar i;
generate for (i=0; i<64; i=i+1) begin : gen_for_dec_6_64
    assign co[i] = (in == i);
end endgenerate

endmodule

/*generate                      // 【大门开】开始启动生成器
    for (i=0; i<16; i=i+1) 
    begin : gen_for_dec_4_16  // 【小门开】开始每一次循环内部的内容
        assign co[i] = (in == i);
    end                       // 【小门关】单次循环内容结束，它和 begin 是一对的
endgenerate                   // 【大门关】生成器彻底关闭，它和 generate 是一对的
*/

