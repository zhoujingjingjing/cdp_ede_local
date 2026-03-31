module mycpu_top(
    input  wire        clk,
    input  wire        resetn,
    // inst sram interface
    output wire        inst_sram_we,
    output wire [31:0] inst_sram_addr,
    output wire [31:0] inst_sram_wdata,
    input  wire [31:0] inst_sram_rdata,
    // data sram interface
    output wire        data_sram_we,
    output wire [31:0] data_sram_addr,
    output wire [31:0] data_sram_wdata,
    input  wire [31:0] data_sram_rdata,
    // trace debug interface
    output wire [31:0] debug_wb_pc,
    output wire [ 3:0] debug_wb_rf_we,//写使能为什么4位？
    output wire [ 4:0] debug_wb_rf_wnum,//写了哪个寄存器
    output wire [31:0] debug_wb_rf_wdata//写了什么数据
);
reg         reset;
always @(posedge clk) reset <= ~resetn;

reg         valid;
always @(posedge clk) begin
    if (reset) begin
        valid <= 1'b0;
    end
    else begin
        valid <= 1'b1;
    end
end

/*.............信号定义..........................*/

//一、PC
wire [31:0] seq_pc;
wire [31:0] nextpc;
wire        br_taken;//控制信号1，表示是否分支跳转
wire [31:0] br_target;
wire [31:0] inst;
reg  [31:0] pc;

//二、指令译码
wire [11:0] alu_op;//控制信号2，表示ALU的操作类型，新增
//wire        load_op;//干什么的?
wire        src1_is_pc;//控制信号3，ALU的src1是pc还是RD1，新增
wire        src2_is_imm;//控制信号4，ALU的src2是立即数还是RD2
wire        src_reg_is_rd;//控制信号5，refile读端口2的地址是rd还是rk
wire        res_from_mem;//控制信号6，要写回refile的结果来自mem还是ALU
wire        dst_is_r1;//控制信号7，要回的目标寄存器dest是rd还是r1，新增
wire        gr_we;//控制信号8，refile写使能
wire        mem_we;//控制信号9，mem写使能

//控制信号4.1：在ALU的sr2不是RD2而是立即数的前提下，区分imm是4、ui15、si12、si20
wire        src2_is_4;
wire        need_ui5;
wire        need_si12;
wire        need_si20;
//控制信号10，分支跳转指令需要的立即数位宽选择
wire        need_si16;
wire        need_si26;


wire [4: 0] dest;//7、选rd还是r1
wire [31:0] rj_value;
wire [31:0] rkd_value;//5、选rd还是rk
wire [31:0] imm;//4、ALU的src2的立即数值
wire [31:0] br_offs;//10、pc+imm分支跳转指令的跳转偏移量
wire [31:0] jirl_offs;//jirl指令的跳转偏移量
wire        rj_eq_rd;//分支指令中比较寄存器值是否相等的结果

wire [ 5:0] op_31_26;
wire [ 3:0] op_25_22;
wire [ 1:0] op_21_20;
wire [ 4:0] op_19_15;
wire [ 4:0] rd;
wire [ 4:0] rj;
wire [ 4:0] rk;
wire [11:0] i12;//addi、ld、st立即数12位,slli、srli、srai指令shamt5位在i12[4:0]中?
wire [19:0] i20;//lu12i_w立即数20位
wire [15:0] i16;//beq、bne、jirl立即数16位
wire [25:0] i26;//b、bl立即数26位

wire [63:0] op_31_26_d;
wire [15:0] op_25_22_d;
wire [ 3:0] op_21_20_d;
wire [31:0] op_19_15_d;

//这些指令操作码31-15位，无立即数，rj、rk→rd
wire        inst_add_w;
wire        inst_sub_w;
wire        inst_slt;
wire        inst_sltu;
wire        inst_nor;
wire        inst_and;
wire        inst_or;
wire        inst_xor;
//这些指令操作码31-15位，5位立即数,rj、ui5→rd
wire        inst_slli_w;
wire        inst_srli_w;
wire        inst_srai_w;
//这些指令操作码31-22位，12位立即数，rj、si12→rd
wire        inst_addi_w;
wire        inst_ld_w;
wire        inst_st_w;
/*这些指令操作码31-26位，立即数:
jirl 16位，pc+4→GR[rd],跳转;                             
beq/bne 16位，跳转；                             
b 26位，跳转；                            
bl 26位,pc+4→GR[r1] ，跳转；                             
lu12i 20位, {si20, 12'b0}→GR[rd]*/
wire        inst_jirl;
wire        inst_b;
wire        inst_bl;
wire        inst_beq;
wire        inst_bne;
wire        inst_lu12i_w;



//三、寄存器堆
wire [ 4:0] rf_raddr1;
wire [31:0] rf_rdata1;
wire [ 4:0] rf_raddr2;
wire [31:0] rf_rdata2;
wire        rf_we   ;
wire [ 4:0] rf_waddr;
wire [31:0] rf_wdata;

//四、ALU
wire [31:0] alu_src1   ;
wire [31:0] alu_src2   ;
wire [31:0] alu_result ;
wire [31:0] final_result;
//五、数据存储器
wire [31:0] mem_result;



/*...............实现逻辑...................*/

//一、PC（IF）
assign seq_pc       = pc + 32'h4;
assign nextpc       = br_taken ? br_target : seq_pc;

always @(posedge clk) begin
    if (reset) begin
        pc <= 32'h1bfffffc;     //trick: to make nextpc be 0x1c000000 during reset 
    end
    else begin
        pc <= nextpc;
    end
end

//二、指令存储器（IF）
assign inst_sram_we    = 1'b0;
assign inst_sram_addr  = pc;
assign inst_sram_wdata = 32'b0;
assign inst            = inst_sram_rdata;

//三、指令译码（ID）

/*1.拆解指令*/
assign op_31_26  = inst[31:26];
assign op_25_22  = inst[25:22];
assign op_21_20  = inst[21:20];
assign op_19_15  = inst[19:15];

assign rd   = inst[ 4: 0];
assign rj   = inst[ 9: 5];
assign rk   = inst[14:10];

assign i12  = inst[21:10];//addi、ld、st立即数12位,slli、srli、srai指令shamt5位在i12[4:0]中
assign i20  = inst[24: 5];//lu12i_w立即数20位
assign i16  = inst[25:10];//beq、bne、jirl立即数16位
assign i26  = {inst[ 9: 0], inst[25:10]};//b、bl立即数26位

/*2.完成指令译码，生成指令类型信号*/
decoder_6_64 u_dec0(.in(op_31_26 ), .out(op_31_26_d ));
decoder_4_16 u_dec1(.in(op_25_22 ), .out(op_25_22_d ));
decoder_2_4  u_dec2(.in(op_21_20 ), .out(op_21_20_d ));
decoder_5_32 u_dec3(.in(op_19_15 ), .out(op_19_15_d ));

assign inst_add_w  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h00];
assign inst_sub_w  = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h02];
assign inst_slt    = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h04];
assign inst_sltu   = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h05];
assign inst_nor    = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h08];
assign inst_and    = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h09];
assign inst_or     = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h0a];
assign inst_xor    = op_31_26_d[6'h00] & op_25_22_d[4'h0] & op_21_20_d[2'h1] & op_19_15_d[5'h0b];
assign inst_slli_w = op_31_26_d[6'h00] & op_25_22_d[4'h1] & op_21_20_d[2'h0] & op_19_15_d[5'h01];
assign inst_srli_w = op_31_26_d[6'h00] & op_25_22_d[4'h1] & op_21_20_d[2'h0] & op_19_15_d[5'h09];
assign inst_srai_w = op_31_26_d[6'h00] & op_25_22_d[4'h1] & op_21_20_d[2'h0] & op_19_15_d[5'h11];
assign inst_addi_w = op_31_26_d[6'h00] & op_25_22_d[4'ha];
assign inst_ld_w   = op_31_26_d[6'h0a] & op_25_22_d[4'h2];
assign inst_st_w   = op_31_26_d[6'h0a] & op_25_22_d[4'h6];
assign inst_jirl   = op_31_26_d[6'h13];
assign inst_b      = op_31_26_d[6'h14];
assign inst_bl     = op_31_26_d[6'h15];
assign inst_beq    = op_31_26_d[6'h16];
assign inst_bne    = op_31_26_d[6'h17];
assign inst_lu12i_w= op_31_26_d[6'h05] & ~inst[25];

/*3.控制信号生成*/

//控制信号2，表示ALU的操作类型，新增
assign alu_op[ 0] = inst_add_w | inst_addi_w | inst_ld_w | inst_st_w
                    | inst_jirl | inst_bl;//这些指令的ALU操作都是sr1+sr2, ld:GR[rj]+si12; st:GR[rj]+si12; jirl:PC+4,bl:pc+4
assign alu_op[ 1] = inst_sub_w;//只有sub_w指令的ALU操作是sr1-sr2
assign alu_op[ 2] = inst_slt;//有符号比较指令，看两个源操作数是否异号，同号时看结果的最高位符号位
assign alu_op[ 3] = inst_sltu;//无符号比较指令，看结果的进位cout，0表示无进位，有借位，sr1<sr2; 1则sr1>=sr2
assign alu_op[ 4] = inst_and;
assign alu_op[ 5] = inst_nor;
assign alu_op[ 6] = inst_or;
assign alu_op[ 7] = inst_xor;
assign alu_op[ 8] = inst_slli_w;
assign alu_op[ 9] = inst_srli_w;
assign alu_op[10] = inst_srai_w;
assign alu_op[11] = inst_lu12i_w;


//控制信号3，ALU的src1是pc还是Refile Data1，新增
assign src1_is_pc    = inst_jirl | inst_bl;
//控制信号4，ALU的src2是立即数还是Refile Data2
assign src2_is_imm   = inst_slli_w |
                       inst_srli_w |
                       inst_srai_w |
                       inst_addi_w |
                       inst_ld_w   |
                       inst_st_w   |
                       inst_lu12i_w|
                       inst_jirl   |
                       inst_bl     ;

//控制信号4.1：在ALU的sr2不是Refile Data2而是立即数的前提下，区分imm是4、ui15、si12、si20
assign src2_is_4  =  inst_jirl | inst_bl;
assign need_ui5   =  inst_slli_w | inst_srli_w | inst_srai_w;
assign need_si12  =  inst_addi_w | inst_ld_w | inst_st_w;
assign need_si20  =  inst_lu12i_w;
//控制信号10
assign need_si16  =  inst_jirl | inst_beq | inst_bne;
assign need_si26  =  inst_b | inst_bl;

//控制信号5，refile读端口2的地址是rd还是rk
assign src_reg_is_rd = inst_beq | inst_bne | inst_st_w;

assign res_from_mem  = inst_ld_w;//控制信号6，要写回refile的结果来自mem还是ALU
assign dst_is_r1     = inst_bl;//控制信号7，要回的目标寄存器dest是rd还是r1，新增
assign gr_we         = ~inst_st_w & ~inst_beq & ~inst_bne & ~inst_b;//控制信号8，refile写使能
assign mem_we        = inst_st_w;//控制信号9，mem写使能



//四、寄存器堆（ID）
assign rf_raddr1 = rj;
assign rf_raddr2 = src_reg_is_rd ? rd :rk;
regfile u_regfile(
    .clk    (clk      ),
    .raddr1 (rf_raddr1),
    .rdata1 (rf_rdata1),
    .raddr2 (rf_raddr2),
    .rdata2 (rf_rdata2),
    .we     (rf_we    ),
    .waddr  (rf_waddr ),
    .wdata  (rf_wdata )
    );

assign rj_value  = rf_rdata1;
assign rkd_value = rf_rdata2;


//五、分支跳转br unit  （EX）
assign rj_eq_rd = (rj_value == rkd_value);
assign br_taken = (   inst_beq  &&  rj_eq_rd
                   || inst_bne  && !rj_eq_rd
                   || inst_jirl
                   || inst_bl
                   || inst_b
                  ) && valid;//控制信号1，为什么别的控制信号不需要vaild，它需要？
           
assign br_offs = need_si26 ? {{ 4{i26[25]}}, i26[25:0], 2'b0} ://其他分支指令的跳转偏移量和pc相加得到跳转目标地址
              /*need_si16*/  {{14{i16[15]}}, i16[15:0], 2'b0} ;

assign jirl_offs = {{14{i16[15]}}, i16[15:0], 2'b0};//jirl指令的跳转偏移量要和GR[rj]寄存器的值相加得到跳转目标地址
assign br_target = (inst_beq || inst_bne || inst_bl || inst_b) ? (pc + br_offs) :
                                                   /*inst_jirl*/ (rj_value + jirl_offs);



//六、ALU（EX）
assign imm = src2_is_4 ? 32'h4                      :
             need_si20 ? {i20[19:0], 12'b0}         :
/*need_ui5 || need_si12*/{{20{i12[11]}}, i12[11:0]} ;

assign alu_src1 = src1_is_pc  ? pc[31:0] : rj_value;
assign alu_src2 = src2_is_imm ? imm : rkd_value;

alu u_alu(
    .alu_op     (alu_op    ),
    .alu_src1   (alu_src1  ),
    .alu_src2   (alu_src2  ),
    .alu_result (alu_result)
    );


//七、数据存储器 （MEM）  
assign data_sram_we    = mem_we && valid;/*为什么别的控制信号不需要vaild，它需要?
                                只有带永久记忆特性的写操作和改写流水线方向的操作，才配带上 valid 安全锁。
                            （都跟时序逻辑器件有关，pc寄存器、数据存储器、寄存器堆，像alu这样的组合逻辑器件就不需要）*/
assign data_sram_addr  = alu_result;
assign data_sram_wdata = rkd_value;

assign mem_result   = data_sram_rdata;/*为什么非搞一个mem_result来接data_sram_rdata，而是直接把data_sram_rdata连到写回寄存器的多路选择器上不行吗？
                                    assign mem_result = inst_ld_b ? { {24{data_sram_rdata[7]}}, data_sram_rdata[7:0] } :
                                                        inst_ld_h ? { {16{data_sram_rdata[15]}}, data_sram_rdata[15:0] } :
                                                        data_sram_rdata;*/
assign final_result = res_from_mem ? mem_result : alu_result;

//八、写回寄存器堆（WB）
assign rf_we    = gr_we && valid;//为什么别的控制信号不需要vaild，它需要?
assign dest          = dst_is_r1 ? 5'd1 : rd;
assign rf_waddr = dest;
assign rf_wdata = final_result;

// debug info generate
assign debug_wb_pc       = pc;
assign debug_wb_rf_we   = {4{rf_we}};//为什么debug_wb_rf_wen是4位的？32位的数据包含了 4个字节。为了方便调试，Trace测试平台要求你的CPU交代得非常详细：你到底写了这32位数据里面的哪几个字节
assign debug_wb_rf_wdata = final_result;
assign debug_wb_rf_wnum = dest;  //写了哪个寄存器

endmodule
