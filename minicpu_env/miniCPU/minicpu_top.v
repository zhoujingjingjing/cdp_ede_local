module minicpu_top(
    input  wire        clk,
    input  wire        resetn,

      /*I SRAM和D SRAM在CPU外*/
    output wire        inst_sram_we,   //cpu给I SRAM 写使能信号，不让写，恒 0
    output wire [31:0] inst_sram_addr, //cpu给I SRAM 指令的地址
    output wire [31:0] inst_sram_wdata,//cpu向I SRAM 写数据，不让写，恒 0
    input  wire [31:0] inst_sram_rdata,//I SRAM 读出指令给cpu
    

    output wire        data_sram_we,   //cpu给D SRAM 写使能信号
    output wire [31:0] data_sram_addr, //cpu给D SRAM 地址
    output wire [31:0] data_sram_wdata,//cpu向D SRAM 写数据
    input  wire [31:0] data_sram_rdata //D SRAM 读出数据给cpu
);

reg         reset;
always @(posedge clk) reset <= ~resetn;//resetn 是外部输入的复位信号，低电平有效。
                                       //为了在电路内部使用方便，我们将它转换为高电平有效的 reset 信号

reg         valid;//指令有效信号，指示当前指令是否有效？
always @(posedge clk) begin
    if (reset) begin
        valid <= 1'b0;//在复位期间，指令无效
    end
    else begin
        valid <= 1'b1;
    end
end

reg  [31:0] pc;
wire [31:0] nextpc;
   
wire [31:0] inst;//从指令存储器读出的指令

wire [ 5:0] op_31_26;
wire [ 3:0] op_25_22;
wire [ 1:0] op_21_20;
wire [ 4:0] op_19_15;
wire [63:0] op_31_26_d;//op_31_26_d 是 op_31_26 的解码结果，位宽为 64 位
wire [15:0] op_25_22_d;
wire [ 3:0] op_21_20_d;
wire [31:0] op_19_15_d;
wire [ 4:0] rd;
wire [ 4:0] rj;
wire [ 4:0] rk;
wire [11:0] i12;//指令中的立即数部分，位宽为 12 位
wire [15:0] i16;//指令中的立即数部分，位宽为 16 位

wire        inst_add_w;//指令类型信号，指示当前指令是否为 add 指令
wire        inst_addi_w;
wire        inst_ld_w;
wire        inst_st_w;
wire        inst_bne;

wire        src2_is_imm;   //控制1：立即数选择信号，指示 ALU 的第二个操作数来自指令中的立即数部分 or refile读出的第二个源寄存器的值
wire        res_from_mem;  //控制2；内存访问结果选择信号，指示写回regfile的数据来自D SRAM 的读出数据 or ALU的运算结果
wire        gr_we;         //控制3：regfile写使能信号，指示是否需要向regfile写数据
wire        mem_we;        //控制4：D SRAM写使能信号，指示是否需要向D SRAM写数据
wire        src_reg_is_rd; //控制5：源寄存器地址选择信号，指示refile第二个源寄存器地址来自指令中的 rd 字段 or rk 字段

wire [31:0] rj_value;      //从regfile读出的第一个源寄存器的值   
wire [31:0] rkd_value;     //从regfile读出的第二个源寄存器的值（如果 src_reg_is_rd 为 1，则来自 rd 字段，否则来自 rk 字段）

wire [ 4:0] rf_raddr1;     //regfile第一个读端口的地址，由指令中的 rj 字段提供
wire [ 4:0] rf_raddr2;    
wire [31:0] rf_wdata;      //写回regfile的数据，由 res_from_mem 信号选择来自 D SRAM 的读出数据还是 ALU 的运算结果


wire        br_taken;     //控制6：分支跳转信号
wire        rj_eq_rd;     //指示从 regfile 读出的第一个源寄存器的值rj_value是否等于第二个源寄存器的值rkd_value
wire [31:0] br_offs;      //分支偏移量，由指令中的立即数部分提供，经过符号扩展和左移后得到
wire [31:0] br_target;    //分支目标地址，由当前指令地址 pc 和分支偏移量 br_offs 相加得到

wire [31:0] imm;          
wire [31:0] alu_src1;
wire [31:0] alu_src2;
wire [31:0] alu_result;

/* pc */
always @(posedge clk) begin
    if (reset) begin
        pc <= 32'h1bfffffc;     //trick: to make nextpc be 0x1c000000 during reset 
    end
    else begin
        pc <= nextpc;
    end
end

/*.............指令存储器..............*/
assign inst_sram_we    = 1'b0;
assign inst_sram_addr  = pc; // pc把指令地址给I SRAM 
assign inst_sram_wdata = 32'b0;
assign inst            = inst_sram_rdata;//从外部I SRAM 读出的指令给 inst 信号

/*.............指令译码.............*/

/*1、拆解指令码为各个字段*/
assign op_31_26 = inst[31:26];
assign op_25_22 = inst[25:22];
assign op_21_20 = inst[21:20];
assign op_19_15 = inst[19:15];
assign rd       = inst[ 4: 0];
assign rj       = inst[ 9: 5];
assign rk       = inst[14:10];
assign i12      = inst[21:10];
assign i16      = inst[25:10];

/*2、将各个字段解码为信号线（每一位信号线代表一个条件）*/
decoder_6_64 u_dec0(.in(op_31_26 ), .co(op_31_26_d ));//把6位的op_31_26 解码为64位的信号线op_31_26_d
decoder_4_16 u_dec1(.in(op_25_22 ), .co(op_25_22_d ));
decoder_2_4  u_dec2(.in(op_21_20 ), .co(op_21_20_d ));
decoder_5_32 u_dec3(.in(op_19_15 ), .co(op_19_15_d ));

/*3、在这里完成指令译码，生成指令类型信号 inst_add_w、inst_addi_w、inst_ld_w、inst_st_w 和 inst_bne*/
assign inst_add_w  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h00];//4部分条件都满足的时候，inst_add_w信号才有效
assign inst_addi_w = op_31_26_d[6'h00] & op_25_22_d[4'ha];
assign inst_ld_w   = op_31_26_d[6'h0a] & op_25_22_d[4'h2];
assign inst_st_w   = op_31_26_d[6'h0a] & op_25_22_d[4'h6];//在这里实现inst_st_w指令的译码
assign inst_bne    = op_31_26_d[6'h17];

/*4、控制信号生成*/
assign src2_is_imm   = inst_ld_w | inst_addi_w | inst_st_w;//在这里实现立即数选择信号
assign res_from_mem  = inst_ld_w;//只有ld_w指令需要从内存读数据写回寄存器，所以res_from_mem信号等于inst_ld_w
assign gr_we         = inst_add_w | inst_ld_w | inst_addi_w;//这三条指令都需要写回refile
assign mem_we        = inst_st_w;//只有st_w指令需要向内存写数据，所以mem_we信号等于inst_st_w
assign src_reg_is_rd = inst_bne | inst_st_w;//bne指令需要rj、rd寄存器对应的操作数做比较，st_w指令需要把rd寄存器对应的值写入rj+offset的内存，
                                            //所以refile第二个源寄存器地址来自指令中的rd字段，而不是rk字段


/*...............寄存器堆...............*/
assign rf_raddr1 = rj;//regfile第一个读端口的地址来自指令中的rj字段
assign rf_raddr2 = src_reg_is_rd ? rd :rk;//regfile第二个读端口的地址根据src_reg_is_rd信号选择来自指令中的rd字段还是rk字段
regfile u_regfile(
    .clk    (clk      ),
    .raddr1 (rf_raddr1),
    .rdata1 (rj_value ),
    .raddr2 (rf_raddr2),
    .rdata2 (rkd_value),
    .we     (gr_we    ),
    .waddr  (rd       ),//像bne、st这样不需要写回rd，而是读rd对应的数，这时候不会出错吗？
    .wdata  (rf_wdata )
    );//在空出的括号里完成引脚匹配


/*...............分支br_unit...............*/
assign br_offs   = {16{i16[15]},i16[15:0]}<<2;//在这里完成br_offs的生成？
assign br_target = pc + br_offs;
assign rj_eq_rd  = (rj_value == rkd_value);
assign br_taken  = valid && inst_bne  && !rj_eq_rd;//本该放到4、控制信号生成:只有当指令有效、指令类型是bne、并且rj_value不等于rkd_value时，才进行分支跳转
assign nextpc    = br_taken ? br_target : pc + 4;//在这里实现nextpc信号的生成

/*...............ALU......................*/
assign imm      = {{20{i12[11]}},i12[11:0]};
assign alu_src1 = rj_value;
assign alu_src2 = src2_is_imm ? imm : rkd_value;//在这里实现alu_src2
assign alu_result = alu_src1+alu_src2;

/*...............数据存储器...............*/
assign data_sram_we    = mem_we;//D SRAM 写使能信号由=之前产生的控制信号mem_we
assign data_sram_addr  = alu_result;
assign data_sram_wdata = rkd_value;

assign rf_wdata = res_from_mem ? data_sram_rdata : alu_result;//在这里完成写回寄存器值的选择

endmodule
                         
