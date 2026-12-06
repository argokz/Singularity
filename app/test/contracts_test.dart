import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:voskhod/core/difficulty.dart';
import 'package:voskhod/core/models.dart';
import 'package:voskhod/core/sim/contracts.dart';
import 'package:voskhod/core/sim/run_generator.dart';

void main() {
  test('загруженный контракт выплачивает награду один раз', () {
    final start = generateRun(seed: 15, difficulty: Difficulty.engineer);
    final offer = contractOffer(start)!;
    expect(acceptContract(start, contractSlot(start), offer).ok, isTrue);
    final world = WorldState.fromJson(
      jsonDecode(jsonEncode(start.toJson())) as Map<String, dynamic>,
    );
    final active = world.contract!;
    expect(active.toJson(), offer.toJson());
    switch (active.kind) {
      case ContractKind.data:
        world.res.data = active.baseline + active.target;
      case ContractKind.outreach:
        world.res.mask = active.baseline + active.target;
      case ContractKind.foothold:
        world.region(active.regionId)!.control =
            active.baseline + active.target;
    }
    final balance = world.res.money;
    updateContract(world);
    updateContract(world);
    expect(world.contract, isNull);
    expect(world.res.money, balance + active.reward);
    expect(contractOffer(world), isNull);
  });

  test(
    'просрочка повышает след один раз и возвращает новые предложения',
    () {
      final world = generateRun(seed: 3, difficulty: Difficulty.engineer);
      final offer = contractOffer(world)!;
      expect(acceptContract(world, contractSlot(world), offer).ok, isTrue);
      final region = world.region(offer.regionId) ?? world.mostExposed;
      final trace = region.trace;
      world.tick = offer.deadline - 1;
      updateContract(world);
      expect(world.contract, isNotNull);
      world.tick++;
      updateContract(world);
      updateContract(world);
      expect(world.contract, isNull);
      expect(
        region.trace,
        closeTo(trace + contractPenalty(world), 1e-9),
      );
      // следующее предложение — в следующем слоте
      while (contractSlot(world) == world.lastContractSlot) {
        world.tick++;
      }
      expect(contractOffer(world), isNotNull);
      expect(acceptContract(world, 0, offer).ok, isFalse);
    },
  );
}
