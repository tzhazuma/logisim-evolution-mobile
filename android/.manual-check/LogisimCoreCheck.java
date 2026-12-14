import com.logisim.evolution.mobile.*;
import java.util.Arrays;

public class LogisimCoreCheck {
    private static void check(boolean condition, String message) {
        if (!condition) throw new AssertionError(message);
    }

    public static void main(String[] args) {
        check(LogicValue.UNKNOWN.not() == LogicValue.ERROR, "NOT(X)");
        check(LogicValue.ZERO.and(LogicValue.UNKNOWN) == LogicValue.ZERO, "0 AND X");
        check(LogicValue.ONE.and(LogicValue.UNKNOWN) == LogicValue.ERROR, "1 AND X");
        check(LogicValue.ZERO.or(LogicValue.UNKNOWN) == LogicValue.ERROR, "0 OR X");
        check(LogicValue.ONE.or(LogicValue.UNKNOWN) == LogicValue.ONE, "1 OR X");
        check(LogicValue.ZERO.xor(LogicValue.UNKNOWN) == LogicValue.ERROR, "0 XOR X");
        check(LogicValue.merge(Arrays.asList(LogicValue.UNKNOWN, LogicValue.ONE)) == LogicValue.ONE,
                "X must yield to a known driver");
        check(LogicValue.merge(Arrays.asList(LogicValue.ZERO, LogicValue.ONE)) == LogicValue.ERROR,
                "0 + 1 conflict");

        Circuit halfAdder = Circuit.halfAdder();
        for (int bits = 0; bits < 4; bits++) {
            boolean a = (bits & 1) != 0;
            boolean b = (bits & 2) != 0;
            halfAdder.findComponent("a").value = a;
            halfAdder.findComponent("b").value = b;
            CircuitSimulator.Result result = CircuitSimulator.simulate(halfAdder);
            check(!result.oscillating, "half adder must converge");
            check(result.valueOf("sum") == LogicValue.of(a ^ b), "sum for " + bits);
            check(result.valueOf("carry") == LogicValue.of(a && b), "carry for " + bits);
        }

        Circuit loop = new Circuit();
        loop.addComponent(new CircuitComponent("n1", ComponentType.NOT, "N1", 0, 0));
        loop.addComponent(new CircuitComponent("n2", ComponentType.NOT, "N2", 100, 0));
        loop.connections.add(new Connection("n1", "n2", 0));
        loop.connections.add(new Connection("n2", "n1", 0));
        check(CircuitSimulator.simulate(loop).oscillating, "two-NOT feedback must oscillate");
        System.out.println("LogisimCoreCheck: all 17 checks passed");
    }
}
